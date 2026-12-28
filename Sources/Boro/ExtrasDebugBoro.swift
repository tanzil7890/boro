import AppKit
import SwiftUI

// MARK: feat/extras - checks and demo states for skins, the Line shape, displays, Game Mode and the tour.

extension ExtrasDebug {
    static func boro(_ cmd: String, _ arg: String) {
        switch cmd {
        case "skin":
            guard let s = BoroSkin(rawValue: arg) else { return }
            if BoroSkin.light.contains(s), s != .classic { AppSettings.shared.prefs.extras.lightSkin = s } else { AppSettings.shared.prefs.extras.skin = s }
        case "opacity": AppSettings.shared.prefs.extras.closedOpacity = Double(arg) ?? 100
        case "line": AppSettings.shared.prefs.boroStyle = .line
        case "game-bar":
            if let c = GameStatsCorner(rawValue: arg) { AppSettings.shared.prefs.extras.gameStatsCorner = c }
            AppSettings.shared.prefs.extras.gameStats = arg != "off"
        case "game-snap":
            try? FileManager.default.createDirectory(at: DebugChannel.snapshotDir, withIntermediateDirectories: true)
            try? GameStatsBar.shared.debugPicture()?.write(to: DebugChannel.snapshotDir.appendingPathComponent("\(arg).png"))
        case "tour": WelcomeTour.shared.show(page: Int(arg) ?? 0)
        case "greet": Greeter.shared.greet(force: true)
        default: break
        }
    }

    static func boroChecks() {
        var c = Checks()
        let s = AppSettings.shared, m = BoroModel.shared
        let before = s.prefs
        defer { s.prefs = before }
        // Skins
        c.equal("classic keeps the original colours", [Theme(dark: true).pill, Theme(dark: false).pill], [.black, Color(white: 0.97)])
        c.equal("classic keeps the original open fill", [Theme(dark: true).openFill, Theme(dark: false).openFill], [0.38, 0.42])
        var p = Prefs(); p.theme = .darkMatte; p.extras.skin = .plum; p.extras.lightSkin = .sand
        c.equal("dark skin with Dark Matte", BoroSkin.active(p), .plum)
        p.theme = .whiteMatte
        c.equal("light skin with White Matte", BoroSkin.active(p), .sand)
        p.extras.lightSkin = .plum
        c.equal("a dark skin never lands on White Matte", BoroSkin.active(p), .classic)
        c.equal("every skin belongs to a theme", Set(BoroSkin.dark + BoroSkin.light).count, BoroSkin.allCases.count)
        for k in BoroSkin.allCases {
            guard let v = k.rgb else { continue }
            let lum = 0.2126 * v.r + 0.7152 * v.g + 0.0722 * v.b
            c.check("text is readable on \(k.rawValue)", BoroSkin.dark.contains(k) ? lum < 0.16 : lum > 0.85, "\(lum)")
        }
        // Opacity
        s.prefs.extras.closedOpacity = 100
        c.equal("solid by default", BoroGeometry.closedOpacity, 1)
        s.prefs.extras.closedOpacity = 5
        c.equal("never below 40%", BoroGeometry.closedOpacity, 0.4)
        // Shapes
        s.prefs.boroStyle = .notch
        let full = m.closedSize
        c.check("Notch never rests as a line", !BoroLine.resting)
        s.prefs.boroStyle = .pill
        c.check("Pill never rests as a line", !BoroLine.resting)
        s.prefs.boroStyle = .line
        c.check("Line rests while nothing is happening", BoroLine.resting)
        c.equal("line without a camera notch", BoroLine.size(notch: nil), CGSize(width: 168, height: 5))
        c.equal("line under a camera notch", BoroLine.size(notch: CGSize(width: 185, height: 32)), CGSize(width: 197, height: 37))
        FocusTimer.shared.toggle()
        c.check("a running timer brings the full boro", !BoroLine.resting)
        c.equal("and it is as large as Notch", m.closedSize, full)
        FocusTimer.shared.reset()
        c.check("back to the line afterwards", BoroLine.resting)
        let old = (try? JSONDecoder().decode(Prefs.self, from: Data(#"{"boroStyle":"pill"}"#.utf8)))?.boroStyle
        c.equal("a saved shape is kept", old, .pill)
        // Displays
        let a = (id: CGDirectDisplayID(1), frame: NSRect(x: 0, y: 0, width: 1512, height: 982))
        let b = (id: CGDirectDisplayID(2), frame: NSRect(x: 1512, y: -200, width: 2560, height: 1440))
        c.equal("same display: stay", BoroScreen.target(pointer: NSPoint(x: 700, y: 500), screens: [a, b], current: 1), nil)
        c.equal("other display: move there", BoroScreen.target(pointer: NSPoint(x: 2000, y: 1000), screens: [a, b], current: 1), 2)
        c.equal("back again", BoroScreen.target(pointer: NSPoint(x: 20, y: 981), screens: [a, b], current: 2), 1)
        c.equal("on the shared edge: stay", BoroScreen.target(pointer: NSPoint(x: 1512, y: 500), screens: [a, b], current: 1), nil)
        c.equal("outside every display: stay", BoroScreen.target(pointer: NSPoint(x: -50, y: 2000), screens: [a, b], current: 1), nil)
        c.equal("current display gone: move to the pointer's", BoroScreen.target(pointer: NSPoint(x: 20, y: 20), screens: [a], current: 2), 1)
        c.equal("main display is the default", BoroScreen.shared.safe.frame, SafeScreen.primary.frame)
        // Games
        c.check("a game by category", GameMode.isGame(info: ["LSApplicationCategoryType": "public.app-category.puzzle-games"], path: "/Applications/A.app"))
        c.check("the plain games category", GameMode.isGame(info: ["LSApplicationCategoryType": "public.app-category.games"], path: ""))
        c.check("a game that supports Game Mode", GameMode.isGame(info: ["GCSupportsGameMode": true], path: ""))
        c.check("a Steam game", GameMode.isGame(info: [:], path: "/Users/x/Library/Application Support/Steam/steamapps/common/B/B.app"))
        c.check("a video app is not a game", !GameMode.isGame(info: ["LSApplicationCategoryType": "public.app-category.video"], path: "/Applications/V.app"))
        c.check("Steam itself is not a game", !GameMode.isGame(info: [:], path: "/Applications/Steam.app"))
        let mac = CGSize(width: 1512, height: 982)
        c.check("full screen", GameMode.fills(mac, screen: mac, notch: 32))
        c.check("full screen below the notch", GameMode.fills(CGSize(width: 1512, height: 950), screen: mac, notch: 32))
        c.check("a zoomed window is not full screen", !GameMode.fills(CGSize(width: 1512, height: 944), screen: mac, notch: 32))
        c.check("no notch: the menu bar strip counts", !GameMode.fills(CGSize(width: 1920, height: 1048), screen: CGSize(width: 1920, height: 1080), notch: 0))
        c.check("Game Mode is not hiding anything", !GameMode.shared.hiding && !s.boroAway)
        let f = NSRect(x: 0, y: 0, width: 1000, height: 600), z = CGSize(width: 200, height: 20)
        c.equal("bar corners", GameStatsCorner.allCases.map { GameStatsBar.origin($0, size: z, in: f) },
                [NSPoint(x: 10, y: 570), NSPoint(x: 790, y: 570), NSPoint(x: 10, y: 10), NSPoint(x: 790, y: 10)])
        if let g = GameStatsBar.readGPU() { c.check("GPU use is a share", (0...1).contains(g), "\(Int(g * 100))%") } else { c.check("no GPU numbers on this Mac: the bar says n/a", true) }
        // Tour
        c.check("the tour stays away from people who update", !WelcomeTour.showIfNew(savedSettings: true))
        s.prefs.extras.welcomeSeen = true
        c.check("and is shown once", !WelcomeTour.showIfNew(savedSettings: false))
        c.report("extras-boro")
    }
}
