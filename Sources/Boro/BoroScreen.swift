import AppKit
import Observation

// MARK: feat/extras - which display the boro is on.
// Main display (the default) is exactly the old behaviour: the screen with the menu bar.
// "Display with the pointer" moves the closed boro to the display the pointer has settled on.

@Observable @MainActor
final class BoroScreen {
    static let shared = BoroScreen()

    /// The chosen display in pointer mode, nil = the main one. Views that read the notch size follow it.
    private(set) var picked: CGDirectDisplayID?
    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored private var pendingID: CGDirectDisplayID?

    /// The boro's screen right now. Falls back to the main one when a display is unplugged.
    var current: NSScreen? {
        let all = NSScreen.screens
        if let picked, let s = all.first(where: { Self.id($0) == picked }) { return s }
        return all.first
    }

    var safe: SafeScreen {
        guard picked != nil, let s = current else { return .primary }
        return SafeScreen(frame: s.frame, visibleFrame: s.visibleFrame, isReal: true)
    }

    static func id(_ s: NSScreen) -> CGDirectDisplayID? {
        (s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    /// Called for pointer moves. Cheap: compares one point with the boro's own screen first.
    /// `busy` keeps the boro where it is while it is open or something is being dragged.
    func pointer(at p: NSPoint, busy: Bool, moved: @escaping @MainActor () -> Void) {
        guard AppSettings.shared.prefs.extras.display == .pointer else {
            if picked != nil { cancel(); picked = nil; moved() }
            return
        }
        let screens = NSScreen.screens
        guard screens.count > 1, !busy else { cancel(); return }
        let list = screens.compactMap { s in Self.id(s).map { (id: $0, frame: s.frame) } }
        guard let target = Self.target(pointer: p, screens: list, current: current.flatMap(Self.id)) else { cancel(); return }
        guard pendingID != target else { return }
        cancel()
        pendingID = target
        // A short wait, so crossing a display on the way to another one does not drag the boro along.
        pending = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled, let self else { return }
            self.pendingID = nil
            guard !BoroModel.shared.expanded else { return }
            self.picked = target
            moved()
        }
    }

    /// The display was unplugged or rearranged.
    func screensChanged() {
        if let picked, !NSScreen.screens.contains(where: { Self.id($0) == picked }) { self.picked = nil }
    }

    /// The display to move to, or nil to stay. A point on the shared edge of two displays stays.
    nonisolated static func target(pointer p: NSPoint, screens: [(id: CGDirectDisplayID, frame: NSRect)], current: CGDirectDisplayID?) -> CGDirectDisplayID? {
        if let c = screens.first(where: { $0.id == current }), c.frame.insetBy(dx: -1, dy: -1).contains(p) { return nil }
        guard let s = screens.first(where: { NSMouseInRect(p, $0.frame, false) }), s.id != current else { return nil }
        return s.id
    }

    private func cancel() { pending?.cancel(); pending = nil; pendingID = nil }
}
