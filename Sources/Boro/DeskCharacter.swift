import AppKit
import SwiftUI

// MARK: feat/desk-character: the character out on the desktop
//
// With "Out on the desktop" on (Settings › Character), the character leaves the notch: it comes down on a
// thread, stands on the Dock's edge (the bottom of the screen's visible frame), wanders a little, watches the
// pointer, and can be patted, picked up and thrown. It is the same character with the same states as in the
// notch (CharacterEngine), drawn by the same rig; while it is out, the notch has no character. It goes back in
// by itself for a full-screen video and for a meeting, in Low Power Mode and with Reduce Motion.
//
// Battery: a pose and its small motions are Core Animation (render server). A 60 Hz timer runs only while it
// travels (a walk, a fall, the thread); standing, sitting and sleeping cost nothing per frame. One mouse-moved
// monitor runs while it is out: it decides when the window takes the mouse, and where the eyes go.

/// The poses a pack can have for the desktop ("desktop" in its manifest).
enum DeskPose: String, CaseIterable {
    case walkA, walkB, drag, perk, boop, sit, lookLeft, lookRight, fall, land, yawn, slump, hello, sleep, carry
}

/// How a character gets along.
enum DeskGait: String {
    case walk, trot, float, bounce, tumble
    /// Points per second at an easy pace.
    var speed: CGFloat {
        switch self {
        case .walk: 52
        case .trot: 86
        case .float: 44
        case .bounce: 70
        case .tumble: 64
        }
    }
    /// Seconds per step: the two walking stills swap, a hop or a bob lasts as long.
    var step: Double {
        switch self {
        case .walk: 0.24
        case .trot: 0.15
        case .float: 1.6
        case .bounce: 0.46
        case .tumble: 0.5
        }
    }
}

/// A character that was thrown or let go: it falls, bounces off the ground, the sides and the top of its screen
/// (all four are walls: it never leaves the screen), and comes to rest. `p` is its feet in screen points (y up),
/// `v` points per second.
struct DeskFlight: Equatable {
    var p: CGPoint
    var v: CGVector
    static let gravity: CGFloat = 2800
    static let bounce: CGFloat = 0.36
    static let grip: CGFloat = 0.62

    /// One step of `dt` seconds. `top` is as high as its feet may go. True once it lies still on the ground.
    mutating func step(_ dt: CGFloat, ground: CGFloat, left: CGFloat, right: CGFloat, top: CGFloat) -> Bool {
        v.dy -= Self.gravity * dt
        p.x += v.dx * dt
        p.y += v.dy * dt
        if p.x < left { p.x = left; v.dx = abs(v.dx) * Self.bounce } else if p.x > right { p.x = right; v.dx = -abs(v.dx) * Self.bounce }
        if p.y > top, top > ground { p.y = top; v.dy = -abs(v.dy) * Self.bounce }
        guard p.y <= ground else { return false }
        p.y = ground
        if abs(v.dy) < 280 {
            v = .zero
            return true
        }
        v.dy = -v.dy * Self.bounce
        v.dx *= Self.grip
        return false
    }
}

enum DeskRules {
    /// Whether the character belongs on the desktop right now. It stays in the notch while it is drawn as
    /// stills (Reduce Motion, Low Power Mode), for a full-screen video and in a meeting.
    static func out(on: Bool, hasPack: Bool, stills: Bool, state: CharacterState) -> Bool {
        on && hasPack && !stills && state != .movie && state != .inMeeting
    }

    /// Where the eyes go for a pointer `dx` points to its right and `dy` above its head (nil: straight ahead).
    /// Close by, and right above or below it, it looks ahead.
    static func look(dx: CGFloat, dy: CGFloat) -> DeskPose? {
        guard abs(dx) > 70, abs(dx) > abs(dy) * 0.5 else { return nil }
        return dx < 0 ? .lookLeft : .lookRight
    }

    /// The speed of a drag at the moment it was let go, from where the pointer was over its last tenth of a
    /// second (points per second, at most 2600 each way).
    static func release(_ samples: [(t: TimeInterval, p: CGPoint)]) -> CGVector {
        guard let last = samples.last else { return .zero }
        let recent = samples.filter { last.t - $0.t <= 0.1 }
        guard let first = recent.first, last.t - first.t > 0.012 else { return .zero }
        let dt = CGFloat(last.t - first.t)
        func cap(_ v: CGFloat) -> CGFloat { min(max(v, -2600), 2600) }
        return CGVector(dx: cap((last.p.x - first.p.x) / dt), dy: cap((last.p.y - first.p.y) / dt))
    }

    /// Coming down from the notch it swings on its thread like a spider. `k`: how far through the way down (0 to 1).
    /// Returns how much of the thread is out (0 to 1) and the angle it hangs at (radians; + is to the right).
    /// It swings fast on a short thread and slower on a long one, widest about a third of the way down, and it
    /// hangs straight again when it reaches the ground.
    static func swing(_ k: Double) -> (out: Double, angle: Double) {
        let k = min(max(k, 0), 1)
        let out = 1 - pow(1 - k, 1.6)
        let wide = pow(k, 0.5) * pow(1 - k, 1.2) / 0.3513          // 0 at both ends, 1 at its widest (k = 0.294)
        let turns = 2.25 * (1 - pow(1 - k, 1.5))
        return (out, 0.56 * wide * sin(turns * 2 * .pi))
    }

    /// Going back up it swings the same way, from wherever it stands: the thread goes to the notch at the angle
    /// `from` (radians; + is to the right of the notch) and is pulled in. Returns how much of the thread is still out
    /// (1 to 0) and the angle it hangs at. It swings through under the notch and back, faster as the thread gets
    /// short, never wider than it started, and hangs straight when it arrives.
    static func swingUp(_ k: Double, from: Double) -> (out: Double, angle: Double) {
        let k = min(max(k, 0), 1)
        return (1 - pow(k, 1.5), from * pow(1 - k, 1.3) * cos(1.75 * pow(k, 1.4) * 2 * .pi))
    }

    /// Let go on the notch, it first dips: its thread lets out and it swings from the angle `from` out to the side
    /// `side` (+1 right, -1 left), where `swingUp` takes over and brings it in. Returns how much of the dip's thread
    /// is out (0 to 1) and the angle it hangs at. It is at rest for a moment at each end, as a swing is.
    static func swingDip(_ k: Double, from: Double, side: Double) -> (out: Double, angle: Double) {
        let k = min(max(k, 0), 1)
        return (1 - pow(1 - k, 2), from + (side * 0.5 - from) * (1 - cos(k * .pi)) / 2)
    }

    /// Slower than this at release, it is put down (it drops straight); faster, it is thrown.
    static let throwSpeed: CGFloat = 320

    /// The pointer is on the notch, or a little around it: the character is let go there to put it back, and nowhere
    /// else. `top` and `midX`: the top edge and the middle of the notch's screen; `notch`: its size.
    static func onNotch(_ p: CGPoint, top: CGFloat, midX: CGFloat, notch: CGSize) -> Bool {
        abs(p.x - midX) <= notch.width / 2 + 60 && p.y >= top - notch.height - 40
    }
}

// MARK: - Window

final class DeskCharacterPanel: NSPanel {
    init(size: CGSize) {
        super.init(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        // Above ordinary windows, below the menu bar and the boro. Not in full-screen Spaces: it lives on the desktop.
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        ignoresMouseEvents = true
        animationBehavior = .none
    }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// The soft shadow under its feet.
private final class DeskShadowView: NSView {
    private let oval = CAShapeLayer()
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        oval.fillColor = NSColor.black.cgColor
        layer?.addSublayer(oval)
    }
    required init?(coder: NSCoder) { fatalError() }

    /// `width`: of the figure. `lift`: how far its feet are off the ground (the shadow shrinks and pales).
    func set(width: CGFloat, lift: CGFloat) {
        let k = max(0.35, 1 - lift / 320)
        let w = max(18, width * 0.74) * k, h = max(5, w * 0.17)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        oval.path = CGPath(ellipseIn: CGRect(x: bounds.midX - w / 2, y: bounds.midY - h / 2, width: w, height: h), transform: nil)
        oval.opacity = Float(0.17 * k)
        CATransaction.commit()
    }
}

final class DeskCharacterView: NSView {
    let rig = CharacterRigView(frame: NSRect(origin: .zero, size: CharacterRigView.design))
    fileprivate let footShadow = DeskShadowView(frame: NSRect(x: 0, y: 0, width: DeskCharacter.size.width, height: 22))

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        rig.darkBackdrop = false
        addSubview(footShadow)
        addSubview(rig)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { DeskCharacter.shared.mouseDown(event) }
    override func mouseDragged(with event: NSEvent) { DeskCharacter.shared.mouseDragged(event) }
    override func mouseUp(with event: NSEvent) { DeskCharacter.shared.mouseUp(event) }
    override func rightMouseDown(with event: NSEvent) { DeskCharacter.shared.showMenu(event, in: self) }
}

// MARK: - The character on the desktop

@MainActor
final class DeskCharacter: NSObject {
    static let shared = DeskCharacter()

    /// The window: the rig's 124 x 120 box with room to hop in, to lean far over in (it hangs at an angle when it
    /// swings on its thread) and for the shadow under it. It takes the mouse only over the figure itself.
    static let size = CGSize(width: 264, height: 214)
    /// From the bottom of the window up to the ground it stands on.
    static let foot: CGFloat = 12

    enum Act: Equatable {
        /// In the notch.
        case home
        /// On its thread, between the notch and the ground.
        case thread(up: Bool)
        case rest, walk, drag, fly
    }

    private(set) var act: Act = .home
    private var panel: DeskCharacterPanel?
    private var view: DeskCharacterView?
    private var threadPanel: NSPanel?

    /// Where it stands: the bottom centre of its art, in screen points.
    private(set) var feet = CGPoint.zero
    private(set) var facingLeft = false
    /// The desk pose shown now (nil: the art of the state), and when it ends (nil: until something else is set).
    private(set) var pose: DeskPose?
    private var poseUntil: Date?
    /// The pose is only its eyes following the pointer.
    private var poseIsLook = false

    private var motion: Timer?
    private var lastStep: CFTimeInterval = 0
    private var walkTo: CGFloat = 0
    private var walkSpeed: CGFloat = 60
    private var stepClock: Double = 0
    private var stepB = false
    private var flight = DeskFlight(p: .zero, v: .zero)
    /// Where its feet may be during the flight: the screen it was let go on, for the whole flight.
    private var box = CGRect.zero
    private var thread: (from: CGPoint, to: CGPoint, start: CFTimeInterval, dur: CFTimeInterval)?
    /// On its thread, swinging.
    private struct Swing {
        /// Down from the notch; up into it from where it stands; a dip on the thread first (it was let go on the notch).
        enum Kind { case down, up, dip }
        var kind: Kind
        /// Where the thread is fixed.
        var anchor: CGPoint
        /// The thread at its longest.
        var length: CGFloat
        var start: CFTimeInterval
        var dur: CFTimeInterval
        /// The angle it starts at (up, dip), and the side a dip swings out to.
        var from: CGFloat = 0
        var side: CGFloat = 1
        /// The thread at the start of a dip.
        var short: CGFloat = 4
        /// It stood upright when the swing began, and leans into the thread over the first moments.
        var leansIn = false
    }
    private var swing: Swing?
    /// Where its head was on the thread a moment ago (a dip hands it to the swing up).
    private var threadEnd = CGPoint.zero
    private var threadLine: CAShapeLayer?
    /// Walking to the notch to go back in.
    private var goingHome = false
    /// The thread is drawn (it is not when it is dropped onto the notch: it just slips in).
    private var threadShown = true
    /// Held over the notch: it is drawn in a little, to say that letting go here puts it back.
    private var hinted = false
    /// Watches Boro's own mouse events for a press on the character in the notch.
    private var homeMonitor: Any?
    private var pullFrom: CGPoint?
    /// It was pulled out of the notch and is still held (the press began in the boro, so its events come here).
    private var pulling = false

    private var nextWander = Date()
    private var paceLeft = false
    private(set) var sitStill = false
    private(set) var napping = false
    private var lastPerk = Date.distantPast
    private var hovering = false
    private var lastLook: CFTimeInterval = 0

    private var monitors: [Any] = []
    private var observer: NSObjectProtocol?
    private var grab = CGPoint.zero
    private var pressed: CGPoint?
    private var samples: [(t: TimeInterval, p: CGPoint)] = []
    private var packID = ""
    /// Where the idle art sits in the rig's box (points from its top left), and how far it hovers.
    private var art = CGRect(x: 22, y: 20, width: 80, height: 100)

    /// Isolated test instances with BORO_TEST_OFFSCREEN=1 keep it far off the real screen.
    private let offscreen: CGFloat = (Env.isolated && ProcessInfo.processInfo.environment["BORO_TEST_OFFSCREEN"] == "1") ? -30000 : 0

    private var engine: CharacterEngine { CharacterEngine.shared }
    private var gait: DeskGait { engine.pack?.gait ?? .walk }
    var isOut: Bool { act != .home }

    // MARK: Out and home

    /// Called every second by the character engine (and when a setting changes): leaves the notch or goes
    /// back in when it should, and decides what to do next while it stands around.
    func think() {
        watchNotch()
        let e = engine
        let want = DeskRules.out(on: e.prefs.desktop, hasPack: e.pack != nil, stills: e.stills, state: e.frame.state) && !e.screensAsleep
        if want, act == .home {
            comeOut()
        } else if !want, act != .home, !goingHome {
            // Nothing to animate with (the character was switched off, stills only): it is simply back.
            if e.pack == nil || e.stills || e.screensAsleep { close() } else { goHome() }
        }
        guard act != .home else { return }
        // Its eyes only follow the pointer while it stands around with nothing on.
        if poseIsLook, e.frame.state != .idle || napping || sitStill { pose = nil; poseIsLook = false }
        show()
        guard act == .rest else { return }
        stayOnGround()
        behave()
    }

    private func comeOut() {
        guard let screen = BoroScreen.shared.current ?? NSScreen.main, let pack = engine.pack else { return }
        build()
        fit(pack)
        napping = false
        goingHome = false
        let top = screen.frame.maxY - (HardwareNotch.size?.height ?? (screen.frame.maxY - screen.visibleFrame.maxY))
        let from = CGPoint(x: screen.frame.midX, y: top - art.height - 4)
        let anchor = CGPoint(x: screen.frame.midX, y: top)
        feet = from
        setFacing(left: false)
        act = .thread(up: false)
        threadShown = true
        resetStage()
        lift(true)
        setPose(.drag)
        show()
        place()
        panel?.orderFrontRegardless()
        engine.setAway(true)
        // Down like a spider: it swings on its thread while the thread lets out (see `step`).
        thread = nil
        swing = Swing(kind: .down, anchor: anchor, length: max(40, anchor.y - ground(at: from) - art.height), start: CACurrentMediaTime(), dur: 2.6)
        run()
    }

    /// Back to the notch: from wherever it stands, its thread goes to the notch and it swings up on it.
    func goHome() {
        guard act != .home, !goingHome else { return }
        guard act == .rest || act == .walk else { close(); return }
        goingHome = true
        napping = false
        climb()
    }

    /// Up into the notch on its thread. `hanging`: it already hangs on the thread, with its head there (after a
    /// dip); otherwise it stands, and its thread goes up from its head.
    private func climb(hanging: CGPoint? = nil) {
        guard let screen = BoroScreen.shared.current ?? NSScreen.main else { close(); return }
        halt()
        stopGait()
        let top = screen.frame.maxY - (HardwareNotch.size?.height ?? (screen.frame.maxY - screen.visibleFrame.maxY))
        let anchor = CGPoint(x: screen.frame.midX, y: top), head = hanging ?? CGPoint(x: feet.x, y: feet.y + art.height)
        let length = max(8, hypot(head.x - anchor.x, head.y - anchor.y))
        act = .thread(up: true)
        threadShown = true
        lift(true)
        setPose(.drag)
        thread = nil
        // A longer way takes a little longer.
        swing = Swing(kind: .up, anchor: anchor, length: length, start: CACurrentMediaTime(), dur: 1.6 + 1.0 * Double(min(1, length / 900)),
                      from: atan2(head.x - anchor.x, max(anchor.y - head.y, 1)), leansIn: hanging == nil)
        run()
    }

    private func close() {
        motion?.invalidate(); motion = nil
        stopGait()
        threadPanel?.orderOut(nil)
        panel?.orderOut(nil)
        removeMonitors()
        act = .home
        goingHome = false
        thread = nil
        swing = nil
        pose = nil
        hovering = false
        pulling = false
        pressed = nil
        resetStage()
        lift(false)
        engine.setAway(false)
    }

    /// Held, in the air or on its thread, its window is above everything (the menu bar and the boro too), so it shows
    /// right up to the top edge of the screen. Standing around it is an ordinary floating window, under the menu bar.
    private func lift(_ up: Bool) {
        panel?.level = up ? NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 2) : .floating
    }

    /// The stage as it starts: not turned, not squashed, nothing moving.
    private func resetStage() {
        hinted = false
        guard let stage = view?.rig.stage else { return }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        stage.removeAllAnimations()
        stage.transform = CATransform3DIdentity
        CATransaction.commit()
    }

    private func build() {
        if panel == nil {
            let p = DeskCharacterPanel(size: Self.size)
            let v = DeskCharacterView(frame: NSRect(origin: .zero, size: Self.size))
            p.contentView = v
            panel = p
            view = v
        }
        if monitors.isEmpty {
            let moved: (NSEvent) -> Void = { _ in MainActor.assumeIsolated { DeskCharacter.shared.pointerMoved() } }
            if let g = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged], handler: moved) { monitors.append(g) }
            if let l = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged], handler: { e in moved(e); return e }) { monitors.append(l) }
        }
        if observer == nil {
            observer = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { DeskCharacter.shared.think() }
            }
        }
    }

    private func removeMonitors() {
        monitors.forEach { NSEvent.removeMonitor($0) }
        monitors = []
    }

    // MARK: Drawing

    /// The rig's place in the window for this pack: its idle art stands on the ground line.
    private func fit(_ pack: CharacterPack) {
        guard let view else { return }
        packID = pack.id
        art = CharacterRigView.artRect(pack) ?? CGRect(x: 22, y: 20, width: 80, height: 100)
        let box = CharacterRigView.design
        // A floater hangs a little over the ground.
        let hover: CGFloat = pack.gait == .float ? 5 : 0
        view.rig.frame = NSRect(x: (Self.size.width - box.width) / 2, y: Self.foot - (box.height - art.maxY) + hover, width: box.width, height: box.height)
        // A wheel turns about its middle; the others rock and squash about their feet.
        view.rig.stagePivot = pack.gait == .tumble ? CGPoint(x: art.midX / box.width, y: art.midY / box.height) : CGPoint(x: art.midX / box.width, y: art.maxY / box.height)
        view.footShadow.frame = NSRect(x: 0, y: Self.foot - 11, width: Self.size.width, height: 22)
        view.footShadow.set(width: art.width, lift: 0)
    }

    /// The pose for the rig: the engine's state, or a pose of the desktop, in the pack that is selected.
    private func show() {
        guard let view, let pack = engine.pack else { return }
        if pack.id != packID { fit(pack); stopGait(); if act == .walk { startGait() } }
        var f = engine.frame
        f.gone = false
        f.clones = 0
        f.helpers = []
        f.stills = false
        if napping { f.state = .sleeping }
        var p = pose
        // Asleep on the desktop, a pack that can lie down does.
        if p == nil, f.state == .sleeping { p = .sleep }
        if p == nil, sitStill, f.state == .idle, act == .rest { p = .sit }
        f.desk = p.flatMap { pack.desk[$0.rawValue] != nil ? $0.rawValue : nil }
        view.rig.apply(f, pack: pack)
    }

    private func setPose(_ p: DeskPose?, seconds: Double? = nil, look: Bool = false) {
        pose = p
        poseUntil = seconds.map { Date().addingTimeInterval($0) }
        poseIsLook = look && p != nil
        show()
        if let seconds, let until = poseUntil {
            // It ends on time, not at the engine's next second.
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds + 0.02) { [weak self] in
                guard let self, self.poseUntil == until, self.pose == p, self.act == .rest else { return }
                self.setPose(nil)
            }
        }
    }

    private func setFacing(left: Bool) {
        facingLeft = left
        guard let l = view?.rig.facing else { return }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        l.transform = left ? CATransform3DMakeScale(-1, 1, 1) : CATransform3DIdentity
        CATransaction.commit()
    }

    /// Puts the window where its feet are.
    private func place() {
        guard let panel else { return }
        panel.setFrameOrigin(CGPoint(x: (feet.x - Self.size.width / 2).rounded() + offscreen, y: (feet.y - Self.foot).rounded()))
        let lift = feet.y - ground(at: feet)
        view?.footShadow.isHidden = lift > 260
        view?.footShadow.set(width: art.width, lift: max(0, lift))
        if lift > 1, let v = view {
            // The shadow stays on the ground while the figure is up in the air (as far as the window reaches).
            v.footShadow.frame.origin.y = max(-11, Self.foot - 11 - lift)
        } else {
            view?.footShadow.frame.origin.y = Self.foot - 11
        }
    }

    /// The part of the screen the figure covers (a little more), for the pointer.
    private var hitRect: CGRect {
        let cx = feet.x + (art.midX - CharacterRigView.design.width / 2) * (facingLeft ? -1 : 1)
        return CGRect(x: cx - art.width / 2 - 5, y: feet.y - 2, width: art.width + 10, height: art.height + 8)
    }

    // MARK: Ground

    /// The screen a point is on, or the one nearest to it.
    private func screen(at p: CGPoint) -> NSScreen? {
        func away(_ f: CGRect) -> CGFloat { hypot(max(f.minX - p.x, 0, p.x - f.maxX), max(f.minY - p.y, 0, p.y - f.maxY)) }
        return NSScreen.screens.min { away($0.frame) < away($1.frame) } ?? BoroScreen.shared.current ?? NSScreen.main
    }

    /// Where its feet may be on the screen under a point: between the sides, from the ground up to where its head
    /// touches the top edge of the screen. The screen is a box: held or thrown, it stays inside, and it reaches
    /// every edge of it.
    private func room(at p: CGPoint) -> CGRect {
        let w = walls(at: p), g = ground(at: p)
        let top = max(g + 1, (screen(at: p)?.frame.maxY ?? g + 400) - art.height)
        return CGRect(x: w.lowerBound, y: g, width: w.upperBound - w.lowerBound, height: top - g)
    }

    /// The top of the Dock (or the bottom of the screen) under a point.
    private func ground(at p: CGPoint) -> CGFloat {
        (screen(at: p)?.visibleFrame.minY ?? 0) + 1
    }

    /// How far left and right it may go on its screen.
    private func walls(at p: CGPoint) -> ClosedRange<CGFloat> {
        guard let f = screen(at: p)?.visibleFrame else { return 60...600 }
        let half = art.width / 2
        return (f.minX + half)...max(f.minX + half + 1, f.maxX - half)
    }

    /// The Dock moved, or its display went away: back onto the ground.
    private func stayOnGround() {
        let w = walls(at: feet)
        let x = min(max(feet.x, w.lowerBound), w.upperBound), g = ground(at: CGPoint(x: x, y: feet.y))
        if abs(feet.y - g) > 60 {
            feet.x = x
            drop(CGVector(dx: 0, dy: 0))
        } else if feet.y != g || feet.x != x {
            feet = CGPoint(x: x, y: g)
            place()
        }
    }

    // MARK: What it does by itself

    private func behave() {
        let now = Date()
        if pose != nil, let until = poseUntil, now >= until { setPose(nil) }
        guard pose == nil || poseIsLook, !goingHome else { return }
        switch engine.frame.state {
        case .approval:
            // It comes to the pointer and stops beside it.
            let px = NSEvent.mouseLocation.x - offscreen
            let w = walls(at: feet)
            let target = min(max(px + (px < feet.x ? 74 : -74), w.lowerBound), w.upperBound)
            if abs(target - feet.x) > 130, !napping { walk(to: target, speed: max(230, gait.speed * 2.6)) }
        case .thinking:
            // It paces while the work goes on.
            guard !sitStill, !napping, now >= nextWander else { break }
            paceLeft.toggle()
            let w = walls(at: feet)
            walk(to: min(max(feet.x + (paceLeft ? -90 : 90), w.lowerBound), w.upperBound), speed: gait.speed)
            nextWander = now.addingTimeInterval(Double.random(in: 4...7))
        case .idle:
            guard !sitStill, !napping, now >= nextWander else { break }
            wander()
        default:
            break
        }
    }

    private func wander() {
        let now = Date()
        nextWander = now.addingTimeInterval(Double.random(in: 8...19))
        let roll = Int.random(in: 0..<10)
        if roll < 2, engine.pack?.desk[DeskPose.yawn.rawValue] != nil {
            react(.yawn, seconds: 1.9)
        } else if roll < 4, engine.pack?.desk[DeskPose.sit.rawValue] != nil {
            setPose(.sit, seconds: Double.random(in: 5...9))
        } else {
            let w = walls(at: feet)
            var x = CGFloat.random(in: w)
            if abs(x - feet.x) < 110 { x = feet.x + (x < feet.x ? -150 : 150) }
            walk(to: min(max(x, w.lowerBound), w.upperBound), speed: gait.speed)
        }
    }

    /// Claude Code stopped with an error: its shoulders drop for a moment.
    func workFailed() {
        guard act == .rest else { return }
        react(.slump, seconds: 2.6)
    }

    // MARK: Moving

    private func run() {
        guard motion == nil else { return }
        lastStep = CACurrentMediaTime()
        let t = Timer(timeInterval: 1.0 / 60, repeats: true) { _ in MainActor.assumeIsolated { DeskCharacter.shared.step() } }
        RunLoop.main.add(t, forMode: .common)
        motion = t
    }

    private func halt() {
        motion?.invalidate()
        motion = nil
    }

    func walk(to x: CGFloat, speed: CGFloat) {
        guard act == .rest || act == .walk else { return }
        walkTo = x
        walkSpeed = speed
        if abs(x - feet.x) < 2 { arrive(); return }
        setFacing(left: x < feet.x)
        let starting = act != .walk
        act = .walk
        if starting {
            stepClock = 0
            stepB = false
            setPose(gait == .tumble ? nil : .walkA)
            startGait()
        }
        run()
    }

    private func arrive() {
        stopGait()
        act = .rest
        halt()
        setPose(nil)
        nextWander = max(nextWander, Date().addingTimeInterval(Double.random(in: 5...12)))
        if goingHome { climb() }
    }

    private func step() {
        let now = CACurrentMediaTime()
        let dt = CGFloat(min(now - lastStep, 0.05))
        lastStep = now
        switch act {
        case .walk:
            let dir: CGFloat = walkTo < feet.x ? -1 : 1
            feet.x += dir * walkSpeed * dt
            if (walkTo - feet.x) * dir <= 0 { feet.x = walkTo; place(); arrive(); return }
            stepClock += Double(dt) * Double(walkSpeed / max(gait.speed, 1))
            if gait != .tumble, gait != .float, stepClock >= gait.step {
                stepClock = 0
                stepB.toggle()
                setPose(stepB ? .walkB : .walkA)
            }
            place()
        case .fly:
            let done = flight.step(dt, ground: box.minY, left: box.minX, right: box.maxX, top: box.maxY)
            feet = flight.p
            place()
            if done { land() }
        case .thread(let up):
            if let s = swing, let v = view {
                let k = min(1, (now - s.start) / s.dur)
                let up = s.kind == .up
                let (out, angle): (Double, Double) = switch s.kind {
                case .down: DeskRules.swing(k)
                case .up: DeskRules.swingUp(k, from: Double(s.from))
                case .dip: DeskRules.swingDip(k, from: Double(s.from), side: Double(s.side))
                }
                let a = CGFloat(angle)
                // It hangs along its thread, turned about `pivot` above its feet. If it stood upright when the swing
                // began, it leans into the thread over the first moments.
                let lean = s.leansIn ? a * CGFloat(min(1, k * 7)) : a
                let pivot = v.rig.frame.minY - Self.foot + (1 - v.rig.stagePivot.y) * CharacterRigView.design.height
                let reach = art.height - pivot
                var length = s.short + (s.length - s.short) * CGFloat(out)
                // The thread is never so long that it would swing through the ground.
                if s.kind != .down { length = min(length, (s.anchor.y - ground(at: feet) - pivot - reach * cos(lean)) / max(cos(a), 0.25)) }
                // Its head is on the end of the thread.
                let head = CGPoint(x: s.anchor.x + length * sin(a), y: s.anchor.y - length * cos(a))
                threadEnd = head
                feet = CGPoint(x: head.x + reach * sin(lean), y: head.y - pivot - reach * cos(lean))
                // Turned to the left its picture is mirrored, and so is a turn of it.
                CATransaction.begin(); CATransaction.setDisableActions(true)
                v.rig.stage.setValue(-lean * (facingLeft ? -1 : 1), forKeyPath: "transform.rotation.z")
                // Into the notch it gets smaller over the last stretch.
                if up { v.rig.stage.setValue(k > 0.72 ? 1 - CGFloat((k - 0.72) / 0.28) * 0.5 : 1, forKeyPath: "transform.scale") }
                CATransaction.commit()
                place()
                placeThread(from: s.anchor, to: head, fade: up ? CGFloat(min(1, (1 - k) * 6)) : 1)
                if k >= 1 {
                    swing = nil
                    switch s.kind {
                    case .up:
                        threadPanel?.orderOut(nil)
                        close()
                    case .dip:
                        // At the far end of its dip it is pulled in, from where it hangs.
                        climb(hanging: head)
                    case .down:
                        threadPanel?.orderOut(nil)
                        feet = CGPoint(x: s.anchor.x, y: ground(at: feet))
                        place()
                        land()
                    }
                }
                return
            }
            guard let t = thread else { halt(); return }
            let k = min(1, (now - t.start) / t.dur)
            // Slow at both ends, with a small swing on the way.
            let e = CGFloat(k < 0.5 ? 2 * k * k : 1 - pow(-2 * k + 2, 2) / 2)
            feet = CGPoint(x: t.from.x + (t.to.x - t.from.x) * e + sin(CGFloat(k) * .pi * 3) * 5 * (1 - e), y: t.from.y + (t.to.y - t.from.y) * e)
            place()
            if threadShown, let screen = screen(at: feet) {
                let top = screen.frame.maxY - (HardwareNotch.size?.height ?? (screen.frame.maxY - screen.visibleFrame.maxY))
                placeThread(from: CGPoint(x: feet.x, y: top), to: CGPoint(x: feet.x, y: feet.y + art.height - 6), fade: up ? max(0, 1 - CGFloat(k) * 1.1) : 1)
            }
            if k >= 1 {
                thread = nil
                threadPanel?.orderOut(nil)
                if up { close() } else { feet = t.to; place(); land() }
            }
        default:
            halt()
        }
    }

    /// Let go, or put down: it falls from where it is with this speed.
    private func drop(_ v: CGVector) {
        stopGait()
        lift(true)
        box = room(at: feet)
        feet = CGPoint(x: min(max(feet.x, box.minX), box.maxX), y: min(max(feet.y, box.minY), box.maxY))
        flight = DeskFlight(p: feet, v: v)
        act = .fly
        setPose(.fall)
        run()
    }

    private func land() {
        halt()
        act = .rest
        lift(false)
        tilt(0)
        react(.land, seconds: 0.42)
        nextWander = Date().addingTimeInterval(Double.random(in: 3...7))
    }

    // MARK: The small motions (Core Animation, on the rig's stage)

    private func kf(_ path: String, _ values: [Any], times: [NSNumber]? = nil, dur: CFTimeInterval, repeats: Bool = false, key: String) {
        guard let stage = view?.rig.stage else { return }
        let a = CAKeyframeAnimation(keyPath: path)
        a.values = values
        if let times { a.keyTimes = times }
        a.duration = dur
        a.repeatCount = repeats ? .infinity : 1
        a.timingFunctions = Array(repeating: CAMediaTimingFunction(name: .easeInEaseOut), count: max(values.count - 1, 1))
        a.preferredFrameRateRange = CharacterRigView.rate
        stage.add(a, forKey: key + "." + path)
    }

    private func startGait() {
        stopGait()
        let k = Double(walkSpeed / max(gait.speed, 1)), d = gait.step / max(k, 0.5)
        switch gait {
        case .walk:
            kf("transform.rotation.z", [-0.07, 0.07, -0.07], dur: d * 2, repeats: true, key: "gait")
            kf("transform.translation.y", [0, -2.5, 0], dur: d, repeats: true, key: "gait")
        case .trot:
            kf("transform.translation.y", [0, -4, 0], dur: d, repeats: true, key: "gait")
            kf("transform.rotation.z", [-0.03, 0.03, -0.03], dur: d * 2, repeats: true, key: "gait")
        case .float:
            kf("transform.translation.y", [0, -5, 0], dur: d, repeats: true, key: "gait")
            kf("transform.rotation.z", [0.07, 0.11, 0.07], dur: d, repeats: true, key: "gait")
        case .bounce:
            kf("transform.translation.y", [0, -22, 0], times: [0, 0.5, 1], dur: d, repeats: true, key: "gait")
            kf("transform.scale.y", [0.84, 1.06, 0.84], times: [0, 0.5, 1], dur: d, repeats: true, key: "gait")
        case .tumble:
            // One turn carries it the way round its outline.
            let turn = Double(max(art.width, 40)) * .pi / Double(max(walkSpeed, 1))
            let a = CABasicAnimation(keyPath: "transform.rotation.z")
            a.fromValue = 0; a.toValue = Double.pi * 2
            a.duration = turn
            a.repeatCount = .infinity
            a.preferredFrameRateRange = CharacterRigView.rate
            view?.rig.stage.add(a, forKey: "gait.transform.rotation.z")
        }
    }

    private func stopGait() {
        guard let stage = view?.rig.stage else { return }
        for k in stage.animationKeys() ?? [] where k.hasPrefix("gait.") { stage.removeAnimation(forKey: k) }
    }

    /// A pose for a moment, with the small motion that goes with it.
    private func react(_ p: DeskPose, seconds: Double) {
        setPose(p, seconds: seconds)
        switch p {
        case .boop:
            kf("transform.scale.y", [1, 0.84, 1.07, 1], times: [0, 0.3, 0.65, 1], dur: 0.5, key: "react")
            kf("transform.translation.y", [0, 0, -5, 0], times: [0, 0.3, 0.65, 1], dur: 0.5, key: "react")
        case .perk:
            kf("transform.translation.y", [0, -8, 0], dur: 0.34, key: "react")
        case .land:
            kf("transform.scale.y", [0.7, 1.08, 1], times: [0, 0.6, 1], dur: 0.36, key: "react")
        case .hello:
            kf("transform.rotation.z", [0, -0.06, 0.06, -0.04, 0], dur: 0.9, key: "react")
        case .yawn:
            kf("transform.scale.y", [1, 1.06, 1.06, 1], times: [0, 0.3, 0.7, 1], dur: seconds, key: "react")
        default:
            break
        }
    }

    /// Leans the figure (it swings a little from the pointer that holds it).
    private func tilt(_ angle: CGFloat) {
        guard let stage = view?.rig.stage else { return }
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.12)
        stage.setValue(angle, forKeyPath: "transform.rotation.z")
        CATransaction.commit()
    }

    // MARK: The thread

    /// The thread from the notch (`a`) to its head (`b`), in screen points: one line in a window of its own that
    /// takes no clicks, under the character's window.
    private func placeThread(from a: CGPoint, to b: CGPoint, fade: CGFloat) {
        if threadPanel == nil {
            let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 2)
            p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
            p.isOpaque = false
            p.hasShadow = false
            p.ignoresMouseEvents = true
            p.isReleasedWhenClosed = false
            p.backgroundColor = .clear
            let v = NSView(frame: .zero)
            v.wantsLayer = true
            let line = CAShapeLayer()
            line.strokeColor = NSColor(white: 0.6, alpha: 0.9).cgColor
            line.fillColor = nil
            line.lineWidth = 1.4
            line.lineCap = .round
            v.layer?.addSublayer(line)
            p.contentView = v
            threadLine = line
            threadPanel = p
        }
        guard hypot(a.x - b.x, a.y - b.y) > 3, let panel = threadPanel, let line = threadLine else { threadPanel?.orderOut(nil); return }
        let box = CGRect(x: min(a.x, b.x) - 3, y: min(a.y, b.y) - 3, width: abs(a.x - b.x) + 6, height: abs(a.y - b.y) + 6).integral
        panel.setFrame(box.offsetBy(dx: offscreen, dy: 0), display: false)
        let path = CGMutablePath()
        path.move(to: CGPoint(x: a.x - box.minX, y: a.y - box.minY))
        path.addLine(to: CGPoint(x: b.x - box.minX, y: b.y - box.minY))
        CATransaction.begin(); CATransaction.setDisableActions(true)
        line.frame = CGRect(origin: .zero, size: box.size)
        line.path = path
        CATransaction.commit()
        panel.alphaValue = fade
        if !panel.isVisible {
            panel.orderFrontRegardless()
            self.panel?.orderFrontRegardless()    // the character stays in front of its thread
        }
    }

    // MARK: The pointer

    private func pointerMoved() {
        guard act != .home, let panel else { return }
        var loc = NSEvent.mouseLocation
        loc.x -= offscreen
        let inside = hitRect.contains(loc)
        if act != .drag, pressed == nil {
            let take = inside && (act == .rest || act == .walk)
            if panel.ignoresMouseEvents == take { panel.ignoresMouseEvents = !take }
        }
        if inside != hovering {
            hovering = inside
            // The pointer arrives: it perks up (and wakes from a nap).
            if inside, act == .rest, Date().timeIntervalSince(lastPerk) > 3.5, pose == nil || poseIsLook {
                lastPerk = Date()
                if napping { napping = false }
                react(.perk, seconds: 0.9)
            }
        }
        // Its eyes follow the pointer while it stands around.
        let now = CACurrentMediaTime()
        guard act == .rest, now - lastLook > 0.2, pose == nil || poseIsLook, engine.frame.state == .idle, !napping, !sitStill else { return }
        lastLook = now
        var want = DeskRules.look(dx: loc.x - feet.x, dy: loc.y - (feet.y + art.height))
        // Turned to the left, its picture is mirrored: so are its eyes.
        if facingLeft, let w = want { want = w == .lookLeft ? .lookRight : .lookLeft }
        if want != (poseIsLook ? pose : nil) { setPose(want, look: true) }
    }

    fileprivate func mouseDown(_ e: NSEvent) {
        guard act == .rest || act == .walk else { return }
        var loc = NSEvent.mouseLocation
        loc.x -= offscreen
        pressed = loc
        grab = CGPoint(x: feet.x - loc.x, y: feet.y - loc.y)
        samples = [(e.timestamp, loc)]
    }

    fileprivate func mouseDragged(_ e: NSEvent) {
        guard let start = pressed, !pulling else { return }
        let loc = pointer()
        if act != .drag {
            guard hypot(loc.x - start.x, loc.y - start.y) > 4 else { return }
            // Picked up.
            halt()
            stopGait()
            goingHome = false
            napping = false
            act = .drag
            lift(true)
            setPose(.drag)
        }
        hold(at: loc, time: e.timestamp)
    }

    private func pointer() -> CGPoint {
        var loc = NSEvent.mouseLocation
        loc.x -= offscreen
        return loc
    }

    /// It follows the pointer that holds it.
    private func hold(at loc: CGPoint, time: TimeInterval) {
        let last = samples.last?.p ?? loc
        // Held, it stays on the screen too: every edge stops it, the top as well as the sides.
        let r = room(at: loc)
        feet = CGPoint(x: min(max(loc.x + grab.x, r.minX), r.maxX), y: min(max(loc.y + grab.y, r.minY), r.maxY))
        samples.append((time, loc))
        if samples.count > 12 { samples.removeFirst(samples.count - 12) }
        tilt(min(max((loc.x - last.x) * 0.02, -0.35), 0.35) * (facingLeft ? -1 : 1))
        nearNotch(overNotch(loc))
        place()
    }

    /// Let go: on the notch it goes back in; anywhere else it falls from there (or flies, when it was flicked).
    private func letGo() {
        let loc = samples.last?.p ?? pointer()
        if overNotch(loc) { enterNotch(); return }
        nearNotch(false)
        let v = DeskRules.release(samples)
        drop(hypot(v.dx, v.dy) > DeskRules.throwSpeed ? v : .zero)
    }

    // MARK: In and out of the notch by hand

    private func overNotch(_ loc: CGPoint) -> Bool {
        guard let s = BoroScreen.shared.current ?? NSScreen.main else { return false }
        let n = HardwareNotch.size ?? CGSize(width: 190, height: max(24, s.frame.maxY - s.visibleFrame.maxY))
        return DeskRules.onNotch(loc, top: s.frame.maxY, midX: s.frame.midX, notch: n)
    }

    private func nearNotch(_ on: Bool) {
        guard on != hinted, let stage = view?.rig.stage else { return }
        hinted = on
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.14)
        stage.setValue(on ? 0.72 : 1, forKeyPath: "transform.scale")
        CATransaction.commit()
    }

    /// Let go on the notch: its thread catches it there. It dips on it, swinging out to one side, then swings back up
    /// into the notch and stays there (the setting goes off, as with "Back to the Notch").
    private func enterNotch() {
        guard let screen = BoroScreen.shared.current ?? NSScreen.main else { close(); return }
        halt()
        stopGait()
        goingHome = true
        var p = AppSettings.shared.prefs
        p.character.desktop = false
        AppSettings.shared.prefs = p
        let top = screen.frame.maxY - (HardwareNotch.size?.height ?? (screen.frame.maxY - screen.visibleFrame.maxY))
        let anchor = CGPoint(x: screen.frame.midX, y: top)
        // Its head, where the thread takes hold: under the notch (it may have been held higher than that).
        let head = CGPoint(x: feet.x, y: min(feet.y + art.height, anchor.y - 6))
        let short = max(6, hypot(head.x - anchor.x, head.y - anchor.y)), from = atan2(head.x - anchor.x, anchor.y - head.y)
        // It swings on to the side it was moving to, or across from the side it is on.
        let v = DeskRules.release(samples)
        let side: CGFloat = abs(v.dx) > 80 ? (v.dx > 0 ? 1 : -1) : abs(from) > 0.1 ? (from > 0 ? -1 : 1) : 1
        // The dip: a quarter of the way down the screen, less where there is no room.
        let dip = min(screen.frame.height * 0.26, max(60, anchor.y - ground(at: feet) - art.height - short - 20))
        act = .thread(up: true)
        threadShown = true
        lift(true)
        setPose(.drag)
        nearNotch(false)
        tilt(0)
        thread = nil
        swing = Swing(kind: .dip, anchor: anchor, length: short + dip, start: CACurrentMediaTime(), dur: 0.8, from: from, side: side, short: short, leansIn: true)
        run()
    }

    /// The character in the notch can be pulled out: press on it and drag. (Boro's own mouse events pass here on
    /// their way; it only looks at them.)
    private func watchNotch() {
        guard homeMonitor == nil else { return }
        homeMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { e in
            MainActor.assumeIsolated { DeskCharacter.shared.notchMouse(e) }
            return e
        }
    }

    private func notchMouse(_ e: NSEvent) {
        switch e.type {
        case .leftMouseDown:
            pullFrom = act == .home && CharacterRigView.liveRig(at: NSEvent.mouseLocation) ? NSEvent.mouseLocation : nil
        case .leftMouseDragged:
            if pulling {
                hold(at: pointer(), time: e.timestamp)
            } else if let from = pullFrom {
                let loc = NSEvent.mouseLocation
                if hypot(loc.x - from.x, loc.y - from.y) > 6 {
                    pullFrom = nil
                    pulling = pullOut()
                }
            }
        case .leftMouseUp:
            pullFrom = nil
            if pulling {
                pulling = false
                if act == .drag { letGo() }
                pressed = nil
                samples = []
            }
        default:
            break
        }
    }

    /// Out of the notch by hand: it hangs from the pointer, and falls from where it is let go. False when it
    /// cannot come out now (no character, stills only, a movie, a meeting).
    @discardableResult func pullOut() -> Bool {
        let e = engine
        guard act == .home, let pack = e.pack, DeskRules.out(on: true, hasPack: true, stills: e.stills, state: e.frame.state) else { return false }
        build()
        fit(pack)
        napping = false
        goingHome = false
        thread = nil
        let loc = pointer()
        // It hangs from the pointer by its head.
        grab = CGPoint(x: 0, y: -art.height * 0.72)
        pressed = loc
        samples = [(ProcessInfo.processInfo.systemUptime, loc)]
        setFacing(left: false)
        act = .drag
        // It stays out from now on: the setting goes on (it was off if it had been sent back).
        if !e.prefs.desktop {
            var p = AppSettings.shared.prefs
            p.character.desktop = true
            AppSettings.shared.prefs = p
        }
        resetStage()
        lift(true)
        setPose(.drag)
        let r = room(at: loc)
        feet = CGPoint(x: min(max(loc.x + grab.x, r.minX), r.maxX), y: min(max(loc.y + grab.y, r.minY), r.maxY))
        place()
        panel?.orderFrontRegardless()
        e.setAway(true)
        return true
    }

    fileprivate func mouseUp(_ e: NSEvent) {
        defer { pressed = nil; samples = [] }
        guard pressed != nil else { return }
        if act == .drag {
            letGo()
            return
        }
        guard act == .rest || act == .walk else { return }
        if e.clickCount >= 2 {
            // Twice: the notch opens.
            BoroModel.shared.pinned = false
            BoroModel.shared.setExpanded(true)
            return
        }
        // Patted.
        if act == .walk { stopGait(); act = .rest; halt() }
        if napping { napping = false }
        react(.boop, seconds: 0.75)
        nextWander = max(nextWander, Date().addingTimeInterval(4))
    }

    // MARK: Its menu

    fileprivate func showMenu(_ e: NSEvent, in v: NSView) {
        guard act == .rest || act == .walk else { return }
        let m = NSMenu()
        func item(_ title: String, _ action: Selector, on: Bool = false) -> NSMenuItem {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: "")
            i.target = self
            i.state = on ? .on : .off
            return i
        }
        m.addItem(item(L("Sit Still"), #selector(menuSitStill), on: sitStill))
        m.addItem(item(napping ? L("Wake Up") : L("Take a Nap"), #selector(menuNap)))
        let packs = NSMenuItem(title: L("Character"), action: nil, keyEquivalent: "")
        let sub = NSMenu()
        for p in CharacterLibrary.shared.packs {
            let i = item(p.name, #selector(menuPick(_:)), on: p.id == engine.prefs.packID)
            i.representedObject = p.id
            sub.addItem(i)
        }
        packs.submenu = sub
        m.addItem(packs)
        m.addItem(.separator())
        m.addItem(item(L("Back to the Notch"), #selector(menuHome)))
        NSMenu.popUpContextMenu(m, with: e, for: v)
    }

    @objc private func menuSitStill() {
        sitStill.toggle()
        if sitStill, act == .walk { stopGait(); act = .rest; halt(); setPose(nil) }
        if sitStill, poseIsLook { setPose(nil) }
        show()
    }

    @objc private func menuNap() {
        napping.toggle()
        if napping, act == .walk { stopGait(); act = .rest; halt() }
        setPose(nil)
    }

    @objc private func menuPick(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        var p = AppSettings.shared.prefs
        p.character.packID = id
        p.character.enabled = true
        AppSettings.shared.prefs = p
        engine.tick(force: true)
    }

    @objc private func menuHome() { Self.setOnDesktop(false) }

    /// Settings, the menu and the command palette: lets it out, or calls it back for good.
    static func setOnDesktop(_ on: Bool) {
        var p = AppSettings.shared.prefs
        guard p.character.desktop != on else { return }
        p.character.desktop = on
        AppSettings.shared.prefs = p
        CharacterEngine.shared.tick()
    }

    // MARK: Debug (off-screen checks; see Debug.swift)

    /// `out`, `home`, `land`, `walk:<x>`, `pat`, `perk`, `nap`, `still`, `fail`, `throw`, `pose:<name>`, `pack:<id>`, `pull`, `drop`, `tonotch`, `left`, `right`.
    func debug(_ cmd: String, _ arg: String?) {
        switch cmd {
        case "out": Self.setOnDesktop(true); think()
        case "home": Self.setOnDesktop(false)
        case "walk": if let x = arg.flatMap(Double.init) { walk(to: feet.x + x, speed: gait.speed) }
        case "pat": if act == .rest { react(.boop, seconds: 0.75) }
        case "perk": if act == .rest { react(.perk, seconds: 0.9) }
        case "nap": menuNap()
        case "still": menuSitStill()
        case "fail": workFailed()
        case "throw": if act == .rest { drop(CGVector(dx: 900, dy: 1200)) }
        case "pose": if act == .rest { setPose(arg.flatMap(DeskPose.init(rawValue:)), seconds: 30) }
        case "pack":
            if let id = arg, CharacterLibrary.shared.pack(id) != nil {
                var p = AppSettings.shared.prefs
                p.character.packID = id
                AppSettings.shared.prefs = p
                engine.tick(force: true)
            }
        case "pull": pullOut()   // as if dragged out of the notch (it hangs where the pointer is)
        case "drop": if act == .drag { samples = []; pressed = nil; pulling = false; nearNotch(false); drop(.zero) }
        case "tonotch": if act == .drag || act == .rest { enterNotch() }   // as if let go on the notch
        case "left": setFacing(left: true)
        case "right": setFacing(left: false)
        case "land":
            // Skips the thread: stands on the ground at once (stills of it need no waiting).
            if case .thread = act, let to = thread?.to ?? swing.map({ CGPoint(x: $0.anchor.x, y: ground(at: $0.anchor)) }) {
                halt(); thread = nil; swing = nil; threadPanel?.orderOut(nil); resetStage(); lift(false); feet = to; place(); act = .rest; setPose(nil)
            }
        default: break
        }
    }

    /// The window's picture as it is now (no animation in it), on a plain backdrop.
    func debugImage(scale: CGFloat = 2) -> CGImage? {
        guard let v = view, let layer = v.layer else { return nil }
        v.layoutSubtreeIfNeeded()
        let W = Self.size.width, H = Self.size.height
        guard let ctx = CGContext(data: nil, width: Int(W * scale), height: Int(H * scale), bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.setFillColor(NSColor(white: 0.9, alpha: 1).cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: W * scale, height: H * scale))
        ctx.scaleBy(x: scale, y: scale)
        layer.render(in: ctx)
        return ctx.makeImage()
    }

    /// Where it is and what it does, for the debug channel.
    var debugLine: String {
        "act=\(act) feet=\(Int(feet.x)),\(Int(feet.y)) ground=\(Int(ground(at: feet))) pose=\(pose?.rawValue ?? "-") left=\(facingLeft) pack=\(packID) away=\(engine.away)"
    }
}
