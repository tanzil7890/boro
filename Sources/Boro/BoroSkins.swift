import SwiftUI

// MARK: feat/extras - colours for the boro, closed-boro opacity, and the "Line" shape's rules.

extension BoroSkin {
    var title: String {
        switch self {
        case .classic: "Classic"
        case .graphite: "Graphite"
        case .midnight: "Midnight"
        case .forest: "Forest"
        case .plum: "Plum"
        case .espresso: "Espresso"
        case .sand: "Sand"
        case .mist: "Mist"
        }
    }

    /// Colours made for Dark Matte. The others are for White Matte; Classic fits both.
    static let dark: [BoroSkin] = [.classic, .graphite, .midnight, .forest, .plum, .espresso]
    static let light: [BoroSkin] = [.classic, .sand, .mist]

    /// The boro's own colour, nil for Classic (black or white, as before).
    var rgb: (r: Double, g: Double, b: Double)? {
        switch self {
        case .classic: nil
        case .graphite: (0.145, 0.15, 0.165)
        case .midnight: (0.05, 0.075, 0.17)
        case .forest: (0.04, 0.125, 0.09)
        case .plum: (0.135, 0.06, 0.16)
        case .espresso: (0.145, 0.095, 0.07)
        case .sand: (0.955, 0.915, 0.85)
        case .mist: (0.875, 0.915, 0.95)
        }
    }

    var pill: Color? { rgb.map { Color(.sRGB, red: $0.r, green: $0.g, blue: $0.b, opacity: 1) } }

    /// Opaque gradient for "Reduce transparency".
    var matte: [Color]? {
        rgb.map { c in [1.12, 1.0, 0.9].map { k in Color(.sRGB, red: min(c.r * k, 1), green: min(c.g * k, 1), blue: min(c.b * k, 1), opacity: 1) } }
    }

    /// The skin for the current theme.
    static func active(_ p: Prefs) -> BoroSkin {
        let s = p.theme == .darkMatte ? p.extras.skin : p.extras.lightSkin
        return (p.theme == .darkMatte ? dark : light).contains(s) ? s : .classic
    }
}

extension BoroGeometry {
    /// How solid the closed boro is. Peeks, celebrations and the pointer resting on it always get a solid one.
    static var closedOpacity: Double {
        let m = BoroModel.shared
        guard m.peek == nil, m.celebration == nil, !m.hoveringClosed else { return 1 }
        return min(max(AppSettings.shared.prefs.extras.closedOpacity, 40), 100) / 100
    }
}

/// "Line": only a thin line at the top edge until there is something to show.
@MainActor
enum BoroLine {
    static let thickness: CGFloat = 5
    static let width: CGFloat = 168

    /// True while the boro is just the line.
    static var resting: Bool {
        guard AppSettings.shared.prefs.boroStyle == .line else { return false }
        let m = BoroModel.shared
        return m.peek == nil && m.celebration == nil && m.currentPermission == nil && !m.permissionWaiting && !m.hoverControls
            && !NowPlaying.shared.isPlaying && !FocusTimer.shared.running && FootballService.shared.pillMatch == nil
            && MessageStore.shared.inPill == nil && !ChromeAmbilight.shared.playing
            && !(AppSettings.shared.prefs.cameraGuard && (CameraGuard.shared.cameraInUse || CameraGuard.shared.micInUse))
    }

    /// On a Mac with a camera notch the line sits just under the notch.
    static func size(notch: CGSize?) -> CGSize {
        guard let n = notch else { return CGSize(width: width, height: thickness) }
        return CGSize(width: n.width.rounded() + 12, height: n.height.rounded(.up) + thickness)
    }
}
