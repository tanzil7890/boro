import AppKit
import SwiftUI

// MARK: feat/desk-character: the character out on the desktop
//
// With "Out on the desktop" on (Settings › Character), the character leaves the notch: it comes down on a
// thread, stands on the Dock's edge (the bottom of the screen's visible frame), wanders a little, watches the
// pointer, and can be patted, picked up and thrown. Thrown, it swings on its thread (as it does to and from the
// notch), or flies and bounces like a ball: that is a setting. Either way it can be caught in the air. It is the same character with the same states as in the notch
// (CharacterEngine), drawn by the same rig; while it is out, the notch has no character. It goes back in by
// itself for a full-screen video and for a meeting, in Low Power Mode and with Reduce Motion.
//
// Battery: a pose and its small motions are Core Animation (render server). It is moved once per frame of its
// screen (a display link) only while it travels (a walk, a fall, the thread); standing, sitting and sleeping
// cost nothing per frame. One mouse-moved monitor runs while it is out: it decides when the window takes the
// mouse, and where the eyes go. Keeping clear of where you type (DeskTyping.swift) rides on the engine's
// second: no timer and no key listener of its own.
//
// Smoothness: in the air (on a thread, falling) its window covers the screen and the figure and its thread are
// moved inside it, so both are drawn together in each frame, at any fraction of a point, and no window is moved
// or resized. On the ground and held, the window is the figure's size and moves with it, on whole pixels.

/// The poses a pack can have for the desktop ("desktop" in its manifest).
enum DeskPose: String, CaseIterable {
    case walkA, walkB, drag, perk, boop, sit, lookLeft, lookRight, fall, land, yawn, slump, hello, sleep, carry
    /// On its thread: an arm thrown out for a new thread; swinging on it by one arm (a pack whose legs go while it
    /// swings has two steps of that); letting itself down on it.
    case reach, swing, swingB, lower

    /// What a pack that has no art for this pose shows in its place.
    var fallback: DeskPose? {
        switch self {
        case .swingB: .swing
        case .reach, .swing, .lower: .drag
        default: nil
        }
    }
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

/// What it does when it is thrown (Settings › Character, "When thrown").
enum DeskThrow: String, Codable, CaseIterable {
    /// It throws an arm up for a thread and swings on it (`DeskWeb`).
    case thread
    /// It flies like a ball and bounces off the edges of the screen (`DeskFlight`).
    case bounce
}

/// A character that was let go, or thrown down at the ground: it falls, bounces off the ground, the sides and the
/// top of its screen (all four are walls: it never leaves the screen), and comes to rest. So does one that is
/// thrown any way at all, when "When thrown" is set to fly and bounce; otherwise a throw goes on its thread
/// (`DeskWeb`). `p` is its feet in screen points (y up), `v` points per second.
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

/// A character that was thrown goes on its thread, as it does to and from the notch. The thread shoots to the top
/// edge of the screen ahead of it and it swings there with the speed it was thrown with: a weight on a thread
/// under gravity, nothing scripted, so a hard throw is a wide, fast swing and a soft one a small one. For a
/// moment it still flies the way it was thrown (the thread only takes up its slack), then the thread holds.
/// At a side of the screen it kicks off on a new thread the other way. Where a wide swing runs out it lets go
/// for a new thread fixed nearer and swings back a little, as a ball would bounce back. Then it fixes a thread
/// nearly straight above it and lets itself down to the ground, where the throw took it. `p` is its head (the
/// end of the thread) in screen points (y up), `v` points per second.
struct DeskWeb: Equatable {
    /// Where it may be: the ground, the sides, the top edge of the screen (threads are fixed there), and how
    /// long it is from head to feet (it hangs along its thread). `ahead`: how far its middle is ahead of the end
    /// of its thread, the way it goes (it hangs by a hand): the side it goes towards is that much nearer.
    struct Room: Equatable {
        var ground: CGFloat, left: CGFloat, right: CGFloat, top: CGFloat, body: CGFloat
        var ahead: CGFloat = 0
    }
    enum Event { case none, thread, landed }

    var p: CGPoint
    var v: CGVector
    /// Where the thread is fixed, and how much of it is out.
    var anchor: CGPoint
    var length: CGFloat
    /// The way it goes on this thread (+1 right, -1 left).
    var dir: CGFloat
    /// Threads so far, this one included.
    var threads = 1
    /// Seconds on this thread, and since it was thrown.
    var age: CGFloat = 0
    var total: CGFloat = 0
    /// The thread holds it (it is not slack).
    var taut = false
    /// It has swung forward on this thread.
    var went = false
    /// It lets itself down on this thread (its last), and for how long it has.
    var lowering = false
    var lowered: CGFloat = 0
    /// The angle its body hangs at (radians), and how fast that turns. Its body follows its thread as a weight
    /// on it would: a little behind while it swings (its feet trail), and a little past when the swing stops or a
    /// new thread takes hold, before it settles. So a new thread turns it round and never snaps it.
    var lean: CGFloat = 0
    var turn: CGFloat = 0

    static let gravity = DeskFlight.gravity
    /// No more threads than this to swing on for one throw (the one it comes down on is one more).
    static let most = 3
    /// What is left of its speed after it kicks off a side.
    static let kick: CGFloat = 0.6
    /// A swing that ends wider than this (radians) is followed by one back, on a thread fixed this much nearer.
    static let wide: CGFloat = 0.55
    static let back: CGFloat = 0.3
    /// The thread is never shorter than this.
    static let short: CGFloat = 70
    /// As far up to a side as it swings (radians).
    static let steep: CGFloat = 1.2
    /// How quickly its body follows its thread (radians per second, as of a spring), and how soon it settles (1: at once).
    static let follow: CGFloat = 12
    static let settle: CGFloat = 0.6

    /// The angle of its thread (radians; + is to the right of where the thread is fixed).
    var angle: CGFloat { atan2(p.x - anchor.x, max(anchor.y - p.y, 1)) }
    /// Its feet: the far end of it, the way its body hangs.
    func feet(_ room: Room) -> CGPoint {
        CGPoint(x: p.x + room.body * sin(lean), y: p.y - room.body * cos(lean))
    }

    /// The speed it sets off with: a hard throw is taken softer, the harder the more. So its thread does not
    /// have to brake it in the air (it never swings up steeper than `steep`), which would show as a jolt.
    static func eased(_ v: CGVector) -> CGVector {
        let speed = hypot(v.dx, v.dy), knee: CGFloat = 900
        guard speed > knee else { return v }
        let k = (knee + (speed - knee) * 0.32) / speed
        return CGVector(dx: v.dx * k, dy: v.dy * k)
    }

    /// Thrown from `head` with the speed `v`.
    init(head: CGPoint, v thrown: CGVector, room: Room) {
        let v = Self.eased(thrown)
        p = head
        self.v = v
        // The way it was thrown; thrown straight up, the way there is more room.
        dir = abs(v.dx) > 40 ? (v.dx > 0 ? 1 : -1) : (head.x - room.left > room.right - head.x ? -1 : 1)
        anchor = .zero
        length = 0
        fix(ahead: abs(v.dx) * 0.3 + 60, room: room)
    }

    /// Fixes the thread on the top edge, `ahead` of its head the way it goes (never beyond the sides).
    private mutating func fix(ahead: CGFloat, least: CGFloat = 140, room: Room) {
        let drop = max(room.top - p.y, 1)
        // Not so far ahead that the thread is nearly level,
        var far = min(min(max(ahead, least), 520), max(least, drop * 1.3))
        // and, low down, not so far that it would have to be pulled up a long way to clear the ground: a swing
        // dips under where its thread is fixed.
        let dip = p.y - (room.ground + room.body) + 20, long = hypot(far, drop)
        if dip < long - drop { far = min(far, max(40, (2 * drop * dip + dip * dip).squareRoot())) }
        anchor = CGPoint(x: min(max(p.x + dir * far, room.left), room.right), y: room.top)
        length = max(hypot(p.x - anchor.x, p.y - anchor.y), Self.short)
        age = 0
        went = false
        taut = false
        _ = keepInside(room)
    }

    /// `dt` seconds on. `.thread`: it shot a new thread; `.landed`: its feet are on the ground and it is done.
    mutating func step(_ dt: CGFloat, room: Room) -> Event {
        let n = max(1, Int((dt * 240).rounded(.up)))
        var event = Event.none
        for _ in 0..<n {
            switch tick(dt / CGFloat(n), room: room) {
            case .landed: return .landed
            case .thread: event = .thread
            case .none: break
            }
        }
        return event
    }

    private mutating func tick(_ h: CGFloat, room: Room) -> Event {
        age += h
        total += h
        var event = Event.none
        let floor = room.ground + room.body          // as low as its head hangs
        // How fast the thread lets out.
        var out: CGFloat = 0
        if lowering {
            lowered += h
            // Quicker after the first moment, gently at the end.
            out = min(min(1250, 300 + 2400 * lowered), max(90, (anchor.y - floor - length) * 6))
            length += out * h
        } else {
            // Pulled in until the swing clears the ground: firmly at first, then easing off.
            let clear = max(Self.short, anchor.y - floor - 26)
            if length > clear { length = max(clear, length - min(1100 * h, (length - clear) * (1 - exp(-h / 0.08)) + 20 * h)) }
        }

        v.dy -= Self.gravity * h
        // The air slows it a little; much more while it lets itself down, so that it arrives hanging still.
        let slow = max(0, 1 - (lowering ? 1.9 : 0.16) * h)
        v.dx *= slow
        v.dy *= slow
        p.x += v.dx * h
        p.y += v.dy * h

        // The thread: it holds at its length, and slack is taken up at once (it is always a straight line).
        let rx = p.x - anchor.x, ry = p.y - anchor.y, d = hypot(rx, ry)
        if d > length {
            let nx = rx / d, ny = ry / d
            p = CGPoint(x: anchor.x + nx * length, y: anchor.y + ny * length)
            let away = v.dx * nx + v.dy * ny
            if away > out {
                v.dx -= (away - out) * nx
                v.dy -= (away - out) * ny
            }
            taut = true
        } else {
            if d < length - 0.01 { taut = false }
            length = max(d, Self.short)
        }
        // Its body follows the thread.
        turn += (Self.follow * Self.follow * (angle - lean) - 2 * Self.settle * Self.follow * turn) * h
        lean += turn * h
        // It never swings up steeper than `steep`: the thread takes the rest of a throw that is too hard.
        if taut, !lowering {
            let a = angle, along = v.dx * cos(a) + v.dy * sin(a)
            if along * a > 0 || abs(a) < 0.02 {
                let rise = cos(a) - cos(Self.steep), most = rise > 0 ? sqrt(2 * Self.gravity * length * rise) : 0
                let speed = hypot(v.dx, v.dy)
                if speed > most {
                    let k = (most + (speed - most) * exp(-h / 0.12)) / speed
                    v.dx *= k
                    v.dy *= k
                }
            }
        }

        // The sides: neither its head nor its feet pass them.
        if let side = keepInside(room) {
            let into = v.dx * side
            if into > 0 {
                if !lowering, threads < Self.most, into > 240 {
                    // It kicks off, on a new thread the other way.
                    v.dx = -side * into * Self.kick
                    v.dy *= Self.kick
                    dir = -side
                    threads += 1
                    fix(ahead: abs(v.dx) * 0.3 + 60, room: room)
                    event = .thread
                } else {
                    v.dx = -side * into * DeskFlight.bounce
                }
            }
        }
        // The top.
        if p.y > room.top - 2 {
            p.y = room.top - 2
            if v.dy > 0 { v.dy = -v.dy * DeskFlight.bounce }
        }
        // The ground.
        let fy = p.y - room.body * cos(lean)
        if fy <= room.ground {
            p.y += room.ground - fy
            if lowering || hypot(v.dx, v.dy) < 150 || total > 8 { return .landed }
            if v.dy < 0 {
                v.dy = -v.dy * DeskFlight.bounce
                v.dx *= DeskFlight.grip
            }
        }

        if taut, !lowering {
            if v.dx * dir > 40 { went = true }
            // It hangs still under its thread (thrown straight up at it).
            let still = age > 0.3 && abs(angle) < 0.12 && hypot(v.dx, v.dy) < 30
            if went && v.dx * dir <= 0 {
                // The swing has run out. The first, if it was wide, is followed by one back the other way, on a
                // new thread fixed nearer (so it is weaker); after that it lets itself down.
                if abs(angle) > Self.wide, threads < 2 {
                    let reach = abs(p.x - anchor.x)
                    dir = -dir
                    threads += 1
                    fix(ahead: reach * Self.back, least: 60, room: room)
                    event = .thread
                } else {
                    if settle(room) { event = .thread }
                }
            } else if still {
                lowering = true
            }
        }
        // It never hangs about for long.
        if total > 5.5, !lowering { lowering = true }
        return event
    }

    /// Keeps its head and its feet between the sides. Returns the side it was at (+1 right, -1 left).
    private mutating func keepInside(_ room: Room) -> CGFloat? {
        let fx = p.x + room.body * sin(lean)
        let over = max(p.x, fx) - (room.right - (dir > 0 ? room.ahead : 0)), under = room.left + (dir < 0 ? room.ahead : 0) - min(p.x, fx)
        if over > 0 { p.x -= over; return 1 }
        if under > 0 { p.x += under; return -1 }
        return nil
    }

    /// It lets itself down from here. Out at the side of its thread, it first fixes a new one nearly straight
    /// above it, so it comes down where the swing took it, swaying a little. True when it shot a new thread.
    private mutating func settle(_ room: Room) -> Bool {
        lowering = true
        lowered = 0
        guard abs(angle) > 0.2 else { return false }
        let drop = room.top - p.y
        anchor = CGPoint(x: min(max(p.x - dir * min(70, drop * 0.12), room.left), room.right), y: room.top)
        length = max(hypot(p.x - anchor.x, p.y - anchor.y), Self.short)
        threads += 1
        age = 0
        taut = false
        _ = keepInside(room)
        return true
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

    // MARK: Keeping clear of where you type (DeskTyping.swift)

    /// A key pressed less than this long ago is a new one since the character last looked (it looks once a second).
    static let typingFresh: Double = 1.6
    /// The place you type at is kept clear for this long after the last key: a pause to think is not the end of it.
    static let typingLull: Double = 8
    /// Room for your words on each side of the text cursor (points).
    static let typingRoom: CGFloat = 160

    /// The stretch of ground to keep clear for text typed at `spot`: the text cursor, or with `exact` false the
    /// whole text field (screen points, y up). nil if that is not down where the character stands, from `ground`
    /// up to its `height`.
    static func typingZone(_ spot: CGRect, exact: Bool, ground: CGFloat, height: CGFloat) -> ClosedRange<CGFloat>? {
        guard spot.maxY > ground - 6, spot.minY < ground + height + 14 else { return nil }
        let room = exact ? typingRoom : 16
        return (spot.minX - room)...(spot.maxX + room)
    }

    /// Where a character whose middle is at `x`, `half` wide to each side, goes to be clear of `zone`, between
    /// the `walls`: out on the side it is nearer to, or on the other where that one has no room. nil: it is clear
    /// where it is, or there is room on neither side.
    static func stepAside(x: CGFloat, half: CGFloat, zone: ClosedRange<CGFloat>, walls: ClosedRange<CGFloat>) -> CGFloat? {
        let left = zone.lowerBound - half, right = zone.upperBound + half
        guard x > left, x < right else { return nil }
        let canLeft = left >= walls.lowerBound, canRight = right <= walls.upperBound
        if x <= (left + right) / 2 { return canLeft ? left : canRight ? right : nil }
        return canRight ? right : canLeft ? left : nil
    }

    /// How far it may walk while `zone` is kept clear: its own side of it, so it neither stops there nor walks
    /// through. Standing in it, all of `walls`: it has to get out first.
    static func ownSide(x: CGFloat, half: CGFloat, zone: ClosedRange<CGFloat>, walls: ClosedRange<CGFloat>) -> ClosedRange<CGFloat> {
        let left = zone.lowerBound - half, right = zone.upperBound + half
        if x <= left { return walls.lowerBound...max(walls.lowerBound, min(left, walls.upperBound)) }
        if x >= right { return min(walls.upperBound, max(right, walls.lowerBound))...walls.upperBound }
        return walls
    }

    /// Slower than this at release, it is put down (it drops straight); faster, it is thrown.
    static let throwSpeed: CGFloat = 320

    /// A throw goes on its thread (`DeskWeb`), unless it was thrown down at the ground: then it only falls and
    /// bounces, as it does when it is put down.
    static func onThread(_ v: CGVector) -> Bool {
        hypot(v.dx, v.dy) > throwSpeed && !(v.dy < 0 && -v.dy > abs(v.dx) * 1.4)
    }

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

/// The thread it hangs on: one line, under the figure.
private final class DeskThreadView: NSView {
    let line = CAShapeLayer()
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        line.strokeColor = NSColor(white: 0.6, alpha: 0.9).cgColor
        line.fillColor = nil
        line.lineWidth = 1.4
        line.lineCap = .round
        line.isHidden = true
        layer?.addSublayer(line)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// What the window holds: the figure, and its thread under it. The window is the figure's size while it stands,
/// walks or is held; in the air it covers the screen, and the figure and the thread move inside it.
final class DeskStageView: NSView {
    let figure = DeskCharacterView(frame: NSRect(origin: .zero, size: DeskCharacter.size))
    fileprivate let thread = DeskThreadView(frame: .zero)

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        thread.frame = bounds
        thread.autoresizingMask = [.width, .height]
        addSubview(thread)
        addSubview(figure)
    }
    required init?(coder: NSCoder) { fatalError() }

    // A press just beside the figure (it is caught a little generously in the air) is a press on it.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { DeskCharacter.shared.mouseDown(event) }
    override func mouseDragged(with event: NSEvent) { DeskCharacter.shared.mouseDragged(event) }
    override func mouseUp(with event: NSEvent) { DeskCharacter.shared.mouseUp(event) }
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
        /// Thrown: it swings on its thread (`DeskWeb`).
        case web
    }

    private(set) var act: Act = .home
    private var panel: DeskCharacterPanel?
    private var view: DeskCharacterView?
    private var stageView: DeskStageView?
    /// In the air its window covers the screen it is on: that screen's frame. nil while the window is the
    /// figure's size (standing, walking, held).
    private var stageFrame: CGRect?

    /// Where it stands: the bottom centre of its art, in screen points.
    private(set) var feet = CGPoint.zero
    private(set) var facingLeft = false
    /// The desk pose shown now (nil: the art of the state), and when it ends (nil: until something else is set).
    private(set) var pose: DeskPose?
    private var poseUntil: Date?
    /// The pose is only its eyes following the pointer.
    private var poseIsLook = false

    /// Runs while it travels: one step for each frame of its screen (a timer only if there is no screen).
    private var link: CADisplayLink?
    private var motion: Timer?
    private var lastStep: CFTimeInterval = 0
    private var walkTo: CGFloat = 0
    private var walkSpeed: CGFloat = 60
    private var stepClock: Double = 0
    private var stepB = false
    private var flight = DeskFlight(p: .zero, v: .zero)
    /// Where its feet may be during the flight: the screen it was let go on, for the whole flight.
    private var box = CGRect.zero
    /// Thrown, on its thread: where it is, and the room it has.
    private var web: DeskWeb?
    private var webRoom = DeskWeb.Room(ground: 0, left: 0, right: 0, top: 0, body: 0)
    /// The pose that is drawn (`pose`, or what the pack has in its place).
    private var shownPose: DeskPose?
    /// The place on the figure that is on the end of its thread (it hangs by it), in the rig's box (points from its
    /// top left): the hand, in a pose that holds the thread; else the top of the idle art, in the middle. It moves
    /// over softly when the pose changes (`gripLag` is half way there), so the figure comes under its hand and is
    /// not jerked across.
    private var grip = CGPoint.zero
    private var gripLag = CGPoint.zero
    /// Where the thread is drawn to on the figure. That is the grip, but for the moment its arm is thrown out for a
    /// new thread: then the thread comes from that hand, while it still hangs by its middle.
    private var tip = CGPoint.zero
    private var tipLag = CGPoint.zero
    /// While it swings, a pack whose legs go has two steps: which one, and since when.
    private var swingStep = false
    private var swingClock: Double = 0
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
    /// Where its thread is drawn to: the hand that holds it (see `hang`).
    private var threadEnd = CGPoint.zero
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
    /// When the pointer last moved.
    private var lastPointerMove: CFTimeInterval = 0
    /// The stretch of ground it keeps clear of while you type there (see `watchTyping`).
    private var typing: ClosedRange<CGFloat>?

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
        watchTyping()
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
        setPose(.lower)
        resetGrip()
        show()
        stage(true)
        place()
        panel?.orderFrontRegardless()
        engine.setAway(true)
        // Down like a spider: it swings on its thread while the thread lets out (see `step`).
        thread = nil
        swing = Swing(kind: .down, anchor: anchor, length: max(40, anchor.y - ground(at: from) - hangs(.lower).down), start: CACurrentMediaTime(), dur: 2.6)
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
        stage(true)
        setPose(.lower)
        thread = nil
        // A longer way takes a little longer.
        swing = Swing(kind: .up, anchor: anchor, length: length, start: CACurrentMediaTime(), dur: 1.6 + 1.0 * Double(min(1, length / 900)),
                      from: atan2(head.x - anchor.x, max(anchor.y - head.y, 1)), leansIn: hanging == nil)
        run()
    }

    private func close() {
        halt()
        stopGait()
        stage(false)
        panel?.orderOut(nil)
        removeMonitors()
        act = .home
        goingHome = false
        thread = nil
        swing = nil
        web = nil
        pose = nil
        hovering = false
        pulling = false
        pressed = nil
        typing = nil
        resetStage()
        lift(false)
        engine.setAway(false)
    }

    /// Held, in the air or on its thread, its window is above everything (the menu bar and the boro too), so it shows
    /// right up to the top edge of the screen. Standing around it is an ordinary floating window, under the menu bar.
    private func lift(_ up: Bool) {
        panel?.level = up ? NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 2) : .floating
    }

    /// In the air (`on`) its window covers the screen it is on, and the figure and its thread move inside it: both
    /// are drawn together in each frame, at any fraction of a point, and no window moves. Back on the ground, or
    /// held, the window is the figure's size again and moves with it.
    private func stage(_ on: Bool) {
        guard let panel, let view else { return }
        if on {
            guard let f = screen(at: feet)?.frame, f != stageFrame else { return }
            stageFrame = f
            // The figure goes to its place in the large window before the window grows (and, back on the ground,
            // the window shrinks before the figure goes to its corner): should the two ever show a frame apart,
            // the figure is missing for that frame, and not somewhere else on the screen.
            view.setFrameOrigin(CGPoint(x: feet.x - Self.size.width / 2 - f.minX, y: feet.y - Self.foot - f.minY))
            // The large window takes no clicks; in the air it does only over the figure (see `takeMouse`).
            panel.ignoresMouseEvents = true
            panel.setFrame(f.offsetBy(dx: offscreen, dy: 0), display: false)
            place()
        } else {
            guard stageFrame != nil else { return }
            stageFrame = nil
            hideThread()
            place()
            view.setFrameOrigin(.zero)
        }
    }

    private func hideThread() {
        stageView?.thread.line.isHidden = true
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
            let v = DeskStageView(frame: NSRect(origin: .zero, size: Self.size))
            p.contentView = v
            panel = p
            stageView = v
            view = v.figure
        }
        if monitors.isEmpty {
            let moved: (NSEvent) -> Void = { _ in MainActor.assumeIsolated { DeskCharacter.shared.pointerMoved() } }
            if let g = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged], handler: moved) { monitors.append(g) }
            if let l = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged], handler: { e in moved(e); return e }) { monitors.append(l) }
        }
        if observer == nil {
            observer = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated {
                    // Its screen may be gone: what moves it is tied to a screen.
                    if DeskCharacter.shared.moving { DeskCharacter.shared.halt(); DeskCharacter.shared.run() }
                    DeskCharacter.shared.think()
                }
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
        resetGrip()
    }

    // MARK: Where the thread ends on it

    /// The hand of a pose (the pack's "grips"), in the rig's box, points from its top left. Without one: the top of
    /// the idle art, in the middle.
    private func hand(_ pose: DeskPose?) -> CGPoint {
        var p = pose
        if let pack = engine.pack {
            while let q = p, pack.desk[q.rawValue] == nil { p = q.fallback }
            if let p, let g = pack.grips[p.rawValue], let f = CharacterRigView.deskFrame(pack, pose: p.rawValue) {
                return CGPoint(x: f.minX + g.x * f.width, y: f.minY + g.y * f.height)
            }
        }
        return CGPoint(x: art.midX, y: art.minY)
    }

    /// Hanging straight by the hand of `pose`: how far it is from the end of the thread down to its feet, and how
    /// far its middle is to the side of the thread.
    private func hangs(_ pose: DeskPose) -> (down: CGFloat, aside: CGFloat) {
        guard let v = view else { return (art.height, 0) }
        let g = hand(pose), box = CharacterRigView.design
        return (v.rig.frame.minY - Self.foot + box.height - g.y, abs(g.x - box.width / 2))
    }

    private func resetGrip() {
        grip = hand(nil)
        gripLag = grip
        tip = grip
        tipLag = grip
    }

    /// The grip, and where the thread is drawn to, go over to where the pose has them: slowly at first and at the
    /// end (two steps, one after the other).
    private func easeGrip(_ dt: CGFloat) {
        let k = 1 - exp(-dt / 0.045)
        func ease(_ a: inout CGPoint, _ lag: inout CGPoint, to: CGPoint) {
            lag = CGPoint(x: lag.x + (to.x - lag.x) * k, y: lag.y + (to.y - lag.y) * k)
            a = CGPoint(x: a.x + (lag.x - a.x) * k, y: a.y + (lag.y - a.y) * k)
        }
        // With an arm thrown out it still hangs by its middle; the thread comes from the hand.
        ease(&grip, &gripLag, to: hand(shownPose == .reach ? nil : shownPose))
        ease(&tip, &tipLag, to: hand(shownPose))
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
        // A pose the pack has no art for: the next best one it has (and then the art of the state).
        while let q = p, pack.desk[q.rawValue] == nil { p = q.fallback }
        shownPose = p
        f.desk = p?.rawValue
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

    /// Puts the figure where its feet are: inside the window while that covers the screen, else with the window.
    private func place() {
        guard let panel, let view else { return }
        let o = CGPoint(x: feet.x - Self.size.width / 2, y: feet.y - Self.foot)
        if var f = stageFrame {
            // Carried over to another screen (up to the notch from a second display), the window goes with it.
            if !f.contains(feet), let other = screen(at: feet)?.frame, other != f {
                f = other
                stageFrame = other
                panel.setFrame(other.offsetBy(dx: offscreen, dy: 0), display: false)
            }
            view.setFrameOrigin(CGPoint(x: o.x - f.minX, y: o.y - f.minY))
        } else {
            // On whole pixels (half points on a Retina screen): the smallest steps a window can take.
            let px = max(1, panel.screen?.backingScaleFactor ?? screen(at: feet)?.backingScaleFactor ?? 2)
            panel.setFrame(NSRect(x: (o.x * px).rounded() / px + offscreen, y: (o.y * px).rounded() / px, width: Self.size.width, height: Self.size.height), display: false)
        }
        let lift = feet.y - ground(at: feet)
        view.footShadow.isHidden = lift > 260
        view.footShadow.set(width: art.width, lift: max(0, lift))
        if lift > 1 {
            // The shadow stays on the ground while the figure is up in the air (held, as far as its window reaches).
            view.footShadow.frame.origin.y = stageFrame != nil ? Self.foot - 11 - lift : max(-11, Self.foot - 11 - lift)
        } else {
            view.footShadow.frame.origin.y = Self.foot - 11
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
            let w = range()
            let target = min(max(px + (px < feet.x ? 74 : -74), w.lowerBound), w.upperBound)
            if abs(target - feet.x) > 130, !napping { walk(to: target, speed: max(230, gait.speed * 2.6)) }
        case .thinking:
            // It paces while the work goes on.
            guard !sitStill, !napping, now >= nextWander else { break }
            paceLeft.toggle()
            let w = range()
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
            let w = range()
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

    // MARK: Keeping clear of where you type

    /// Once a second (`think`): while keys are being pressed it finds out where, and gets out of the way. All it
    /// costs while nothing is typed is one number read (how long ago the last key was).
    private func watchTyping() {
        guard engine.prefs.clearOfTyping else { typing = nil; return }
        // A test copy asks nothing: it is told where the typing is (`debug`).
        if !Env.isolated {
            let since = DeskTyping.secondsSinceKey()
            if since >= DeskRules.typingLull {
                typing = nil
            } else if since < DeskRules.typingFresh, act == .rest || act == .walk, !goingHome {
                // A pointer that rests (it is not on its way to the character) may stand for the place. Also one
                // that rests on the character: it walked, or was put, under a pointer that was left there.
                let resting = CACurrentMediaTime() - lastPointerMove > 0.5 ? pointer() : nil
                DeskTyping.locate { [weak self] spot in self?.typed(at: spot, pointer: resting) }
            }
        }
        getClear()
    }

    /// The answer. `spot`: where the front app's text cursor is (nil: it does not say, or is not asked). Then
    /// the pointer stands in for it, if it rests down beside the character: you clicked there to type.
    private func typed(at spot: DeskTyping.Spot?, pointer: CGPoint?) {
        guard engine.prefs.clearOfTyping, act != .home else { typing = nil; return }
        let g = ground(at: feet)
        if let spot {
            typing = DeskRules.typingZone(spot.rect, exact: spot.exact, ground: g, height: art.height)
        } else if let p = pointer {
            typing = DeskRules.typingZone(CGRect(x: p.x, y: p.y, width: 0, height: 2), exact: true, ground: g, height: art.height)
        } else {
            typing = nil
        }
        getClear()
    }

    /// Out of the place you type at, if it stands there or is on its way into it. Told to sit still, or asleep,
    /// it goes all the same: it is in the way.
    private func getClear() {
        guard let zone = typing, act == .rest || act == .walk, !goingHome else { return }
        let w = walls(at: feet), half = art.width / 2
        if let edge = DeskRules.stepAside(x: feet.x, half: half, zone: zone, walls: w) {
            // On its way out already, the short way.
            if act == .walk, (walkTo - feet.x) * (edge - feet.x) > 0, DeskRules.stepAside(x: walkTo, half: half, zone: zone, walls: w) == nil { return }
            // A little further than it must, so that your next words do not send it off again.
            let far = edge + (edge < feet.x ? -1 : 1) * CGFloat.random(in: 30...110)
            napping = false
            walk(to: min(max(far, w.lowerBound), w.upperBound), speed: max(230, gait.speed * 2.6))
        } else if act == .walk {
            // On its way into it, or through it: no further than its edge.
            let r = range()
            if walkTo < r.lowerBound || walkTo > r.upperBound { walk(to: walkTo, speed: walkSpeed) }
        }
    }

    /// How far left and right it may walk now: between the walls of its screen, on its own side of the place
    /// you type at.
    private func range() -> ClosedRange<CGFloat> {
        let w = walls(at: feet)
        guard let zone = typing else { return w }
        return DeskRules.ownSide(x: feet.x, half: art.width / 2, zone: zone, walls: w)
    }

    // MARK: Moving

    private var moving: Bool { link != nil || motion != nil }

    /// Starts moving it: one step for each frame of the screen it is on, worked out for the moment that frame
    /// is shown, so it moves evenly (a timer runs beside the screen's frames, and stutters).
    private func run() {
        guard !moving else { return }
        lastStep = 0
        if let screen = screen(at: feet) ?? NSScreen.main {
            let l = screen.displayLink(target: self, selector: #selector(frame(_:)))
            l.add(to: .main, forMode: .common)
            link = l
        } else {
            let t = Timer(timeInterval: 1.0 / 60, repeats: true) { _ in MainActor.assumeIsolated { DeskCharacter.shared.step(at: CACurrentMediaTime()) } }
            RunLoop.main.add(t, forMode: .common)
            motion = t
        }
    }

    @objc private func frame(_ l: CADisplayLink) {
        step(at: l.targetTimestamp)
    }

    private func halt() {
        link?.invalidate()
        link = nil
        motion?.invalidate()
        motion = nil
    }

    func walk(to x: CGFloat, speed: CGFloat) {
        guard act == .rest || act == .walk else { return }
        // Not into the place you type at, nor through it.
        var x = x
        if typing != nil { let r = range(); x = min(max(x, r.lowerBound), r.upperBound) }
        walkTo = x
        walkSpeed = speed
        if abs(x - feet.x) < 2 { arrive(); return }
        setFacing(left: x < feet.x)
        let starting = act != .walk
        act = .walk
        if starting {
            stepClock = 0
            stepB = false
            // (A pack that turns like a wheel shows one pose for it: its first step, turned by the gait.)
            setPose(.walkA)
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

    private func step(at now: CFTimeInterval) {
        let dt = CGFloat(lastStep == 0 ? 1.0 / 60 : min(max(now - lastStep, 0), 0.05))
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
            takeMouse(covers(pointer()))
            if done { land() }
        case .web:
            guard var w = web, let v = view else { halt(); return }
            let event = w.step(dt, room: webRoom)
            web = w
            // It turns to where its new thread takes it.
            if event == .thread { setFacing(left: w.dir < 0) }
            // What it does on its thread: an arm out for a thread that was just shot, then swinging on it by the
            // arm (legs going, for a pack that has two steps of it), then letting itself down on it.
            swingClock += Double(dt)
            if swingClock >= 0.13 { swingClock = 0; swingStep.toggle() }
            let want: DeskPose = w.age < 0.16 ? .reach : w.lowering ? .lower : swingStep && engine.pack?.desk[DeskPose.swingB.rawValue] != nil ? .swingB : .swing
            if want != pose { setPose(want) }
            easeGrip(dt)
            // Fast, it is drawn out a little along its thread.
            hang(from: w.p, lean: w.lean, in: v, stretch: 1 + 0.07 * min(1, hypot(w.v.dx, w.v.dy) / 1300))
            place()
            // The thread shoots out to where it is fixed; then it is a line from there to its head.
            let k = min(1, w.age / 0.07)
            placeThread(from: CGPoint(x: threadEnd.x + (w.anchor.x - threadEnd.x) * k, y: threadEnd.y + (w.anchor.y - threadEnd.y) * k), to: threadEnd, fade: 1)
            takeMouse(covers(pointer()))
            if event == .landed {
                web = nil
                hideThread()
                unstretch()
                feet = CGPoint(x: min(max(feet.x, box.minX), box.maxX), y: box.minY)
                place()
                land(soft: true)
            }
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
                // It holds the thread: the figure is drawn under its hand.
                easeGrip(dt)
                hang(from: head, lean: lean, in: v)
                // Into the notch it gets smaller over the last stretch.
                if up {
                    CATransaction.begin(); CATransaction.setDisableActions(true)
                    v.rig.stage.setValue(k > 0.72 ? 1 - CGFloat((k - 0.72) / 0.28) * 0.5 : 1, forKeyPath: "transform.scale")
                    CATransaction.commit()
                }
                place()
                placeThread(from: s.anchor, to: threadEnd, fade: up ? CGFloat(min(1, (1 - k) * 6)) : 1)
                if k >= 1 {
                    swing = nil
                    switch s.kind {
                    case .up:
                        hideThread()
                        close()
                    case .dip:
                        // At the far end of its dip it is pulled in, from where it hangs.
                        climb(hanging: head)
                    case .down:
                        hideThread()
                        // Where it hangs (its hand is on the thread, its middle a little to the side of it).
                        let w = walls(at: feet)
                        feet = CGPoint(x: min(max(feet.x, w.lowerBound), w.upperBound), y: ground(at: feet))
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
                hideThread()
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
        stage(true)
        flight = DeskFlight(p: feet, v: v)
        act = .fly
        setPose(.fall)
        run()
    }

    /// Thrown: its thread shoots to the top of the screen ahead of it, and it swings there on it (see `DeskWeb`).
    private func sling(_ v: CGVector) {
        stopGait()
        lift(true)
        box = room(at: feet)
        feet = CGPoint(x: min(max(feet.x, box.minX), box.maxX), y: min(max(feet.y, box.minY), box.maxY))
        stage(true)
        // The room for the end of its thread. It hangs by a hand, its middle a little ahead of the thread: so the
        // side it goes towards is that much nearer. And it is as long as it hangs when it lets itself down.
        webRoom = DeskWeb.Room(ground: box.minY, left: box.minX, right: box.maxX, top: box.maxY + art.height, body: hangs(.lower).down,
                               ahead: max(hangs(.swing).aside, hangs(.lower).aside))
        // It sets off as it was held: by the top of its head, upright.
        resetGrip()
        let top = CGPoint(x: feet.x + (grip.x - CharacterRigView.design.width / 2) * (facingLeft ? -1 : 1), y: feet.y + hangs(.drag).down)
        let w = DeskWeb(head: top, v: v, room: webRoom)
        web = w
        act = .web
        swingStep = false
        swingClock = 0
        setFacing(left: w.dir < 0)
        setPose(.reach)
        run()
    }

    /// On the ground again. `soft`: it let itself down (it settles); otherwise it fell (it squashes).
    private func land(soft: Bool = false) {
        halt()
        act = .rest
        lift(false)
        stage(false)
        tilt(0)
        react(.land, seconds: 0.42, soft: soft)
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
        // A motion that goes on (a walk) keeps to the rig's low rate, for the battery; a short one runs at the
        // screen's own, so it is as even as the flight before it.
        if repeats { a.preferredFrameRateRange = CharacterRigView.rate }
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
    private func react(_ p: DeskPose, seconds: Double, soft: Bool = false) {
        setPose(p, seconds: seconds)
        switch p {
        case .boop:
            kf("transform.scale.y", [1, 0.84, 1.07, 1], times: [0, 0.3, 0.65, 1], dur: 0.5, key: "react")
            kf("transform.translation.y", [0, 0, -5, 0], times: [0, 0.3, 0.65, 1], dur: 0.5, key: "react")
        case .perk:
            kf("transform.translation.y", [0, -8, 0], dur: 0.34, key: "react")
        case .land:
            if soft {
                kf("transform.scale.y", [1, 0.88, 1.03, 1], times: [0, 0.35, 0.75, 1], dur: 0.4, key: "react")
            } else {
                kf("transform.scale.y", [0.7, 1.08, 1], times: [0, 0.6, 1], dur: 0.36, key: "react")
            }
        case .hello:
            kf("transform.rotation.z", [0, -0.06, 0.06, -0.04, 0], dur: 0.9, key: "react")
        case .yawn:
            kf("transform.scale.y", [1, 1.06, 1.06, 1], times: [0, 0.3, 0.7, 1], dur: seconds, key: "react")
        default:
            break
        }
    }

    /// Hangs the figure from `head`, the end of its thread, leaning by `lean` (radians; + is to the right): the
    /// place on it where the thread ends (`grip`, its hand) is put there, and its picture is turned about
    /// `stagePivot`. `stretch`: drawn out along its body by this much (and as much thinner), for speed.
    private func hang(from head: CGPoint, lean: CGFloat, in v: DeskCharacterView, stretch: CGFloat? = nil) {
        let box = CharacterRigView.design, side: CGFloat = facingLeft ? -1 : 1, long = stretch ?? 1, thin = 1 / long.squareRoot()
        // The point it turns about, in the box (from its top left); turned to the left, its picture is mirrored
        // about the middle of the box.
        let px = v.rig.stagePivot.x * box.width, py = v.rig.stagePivot.y * box.height
        // From that point to the grip (y up), as it is drawn: mirrored, and drawn out.
        let gx = (grip.x - px) * side * thin, gy = (py - grip.y) * long, c = cos(lean), s = sin(lean)
        let turnsAt = CGPoint(x: head.x - (gx * c - gy * s), y: head.y - (gx * s + gy * c))
        // Where the thread is drawn to: the same way, from that point to the `tip`.
        let tx = (tip.x - px) * side * thin, ty = (py - tip.y) * long
        threadEnd = CGPoint(x: turnsAt.x + tx * c - ty * s, y: turnsAt.y + tx * s + ty * c)
        feet = CGPoint(x: turnsAt.x - (px - box.width / 2) * side, y: turnsAt.y - (v.rig.frame.minY - Self.foot + box.height - py))
        CATransaction.begin(); CATransaction.setDisableActions(true)
        // A turn of a mirrored picture is mirrored too.
        v.rig.stage.setValue(-lean * side, forKeyPath: "transform.rotation.z")
        if stretch != nil {
            v.rig.stage.setValue(thin, forKeyPath: "transform.scale.x")
            v.rig.stage.setValue(long, forKeyPath: "transform.scale.y")
        }
        CATransaction.commit()
    }

    /// As wide and as tall as it is again (after `hang` drew it out).
    private func unstretch() {
        guard let stage = view?.rig.stage else { return }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        stage.setValue(1, forKeyPath: "transform.scale.x")
        stage.setValue(1, forKeyPath: "transform.scale.y")
        CATransaction.commit()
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

    /// The thread from where it is fixed (`a`) to its head (`b`), in screen points: one line under the figure, in
    /// the same window (which covers the screen while it is on its thread), so the two never part.
    private func placeThread(from a: CGPoint, to b: CGPoint, fade: CGFloat) {
        guard let f = stageFrame, let line = stageView?.thread.line, hypot(a.x - b.x, a.y - b.y) > 3 else { hideThread(); return }
        let path = CGMutablePath()
        path.move(to: CGPoint(x: a.x - f.minX, y: a.y - f.minY))
        path.addLine(to: CGPoint(x: b.x - f.minX, y: b.y - f.minY))
        CATransaction.begin(); CATransaction.setDisableActions(true)
        line.path = path
        line.opacity = Float(fade)
        line.isHidden = false
        CATransaction.commit()
    }

    // MARK: The pointer

    /// The pointer is on the figure. In the air it may hang at an angle and it is moving: there it is a round
    /// area about its middle, a little generous.
    private func covers(_ loc: CGPoint) -> Bool {
        guard act == .fly || act == .web else { return hitRect.contains(loc) }
        let lean = web?.lean ?? 0, half = art.height / 2
        return hypot(loc.x - (feet.x - half * sin(lean)), loc.y - (feet.y + half * cos(lean))) <= max(art.width, art.height) / 2 + 16
    }

    /// The window takes the mouse only while the pointer is on the figure and it can be touched: standing,
    /// walking, and in the air, where it can be caught.
    private func takeMouse(_ inside: Bool) {
        guard let panel, act != .drag, pressed == nil else { return }
        let take = inside && (act == .rest || act == .walk || act == .fly || act == .web)
        if panel.ignoresMouseEvents == take { panel.ignoresMouseEvents = !take }
    }

    private func pointerMoved() {
        guard act != .home, panel != nil else { return }
        lastPointerMove = CACurrentMediaTime()
        let loc = pointer()
        let inside = covers(loc)
        takeMouse(inside)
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
        let loc = pointer()
        if act == .fly || act == .web { catchInAir(at: loc, time: e.timestamp); return }
        guard act == .rest || act == .walk else { return }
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

    /// Caught in the air: its thread lets go and it hangs from the pointer, to be put down or thrown again.
    private func catchInAir(at loc: CGPoint, time: TimeInterval) {
        halt()
        web = nil
        unstretch()
        stage(false)
        goingHome = false
        act = .drag
        lift(true)
        setPose(.drag)
        pressed = loc
        // It is held where it was caught, as far as that is on the figure once it hangs straight.
        grab = CGPoint(x: min(max(feet.x - loc.x, -art.width / 2 + 6), art.width / 2 - 6), y: min(max(feet.y - loc.y, -art.height + 8), -8))
        samples = [(time, loc)]
        hold(at: loc, time: time)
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

    /// Let go: on the notch it goes back in. Anywhere else, thrown, it goes on its thread; put down, or thrown
    /// down at the ground, it falls from there.
    private func letGo() {
        let loc = samples.last?.p ?? pointer()
        if overNotch(loc) { enterNotch(); return }
        nearNotch(false)
        let v = DeskRules.release(samples)
        throwIt(v)
    }

    /// Let go with the speed `v`. Thrown, it goes on its thread, or flies and bounces: as "When thrown" says.
    /// Put down, or thrown down at the ground, it falls.
    private func throwIt(_ v: CGVector) {
        if engine.prefs.thrown == .thread, DeskRules.onThread(v) { sling(v) } else { drop(hypot(v.dx, v.dy) > DeskRules.throwSpeed ? v : .zero) }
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
        stage(true)
        setPose(.lower)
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

    /// `out`, `home`, `land`, `walk:<x>`, `pat`, `perk`, `nap`, `still`, `fail`, `throw[:<vx>,<vy>[,<x>,<y>]]`, `thrown:<thread|bounce>`, `catch`, `pose:<name>`, `pack:<id>`, `pull`, `drop`, `tonotch`, `left`, `right`, `type[:<x>,<y>[,<w>,<h>]]`, `typeat:<x>,<y>`.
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
        case "throw":
            // As if flicked with this speed (points per second; up and to the right without one), from where it
            // is or from where its feet are put first.
            guard act == .rest || act == .walk || act == .drag else { break }
            let n = (arg ?? "").split(separator: ",").compactMap { Double($0) }.map { CGFloat($0) }
            let v = n.count >= 2 ? CGVector(dx: n[0], dy: n[1]) : CGVector(dx: 900, dy: 1200)
            if n.count == 4 { feet = CGPoint(x: n[2], y: n[3]) }
            samples = []; pressed = nil; pulling = false; nearNotch(false)
            throwIt(v)
        case "thrown":   // thrown:<thread|bounce>  what a throw does (the setting)
            if let t = arg.flatMap(DeskThrow.init(rawValue:)) {
                var p = AppSettings.shared.prefs
                p.character.thrown = t
                AppSettings.shared.prefs = p
            }
        case "catch":   // as if pressed on in the air
            if act == .fly || act == .web { catchInAir(at: CGPoint(x: feet.x, y: feet.y + art.height / 2), time: ProcessInfo.processInfo.systemUptime) }
        case "type":
            // As if text were typed at this place on the screen: a text cursor, or with a size a text field whose
            // cursor is not known. Alone: no more typing.
            let n = (arg ?? "").split(separator: ",").compactMap { Double($0) }.map { CGFloat($0) }
            if n.count == 4 { typed(at: DeskTyping.Spot(rect: CGRect(x: n[0], y: n[1], width: n[2], height: n[3]), exact: false), pointer: nil) }
            else if n.count == 2 { typed(at: DeskTyping.Spot(rect: CGRect(x: n[0], y: n[1], width: 0, height: 16), exact: true), pointer: nil) }
            else { typing = nil }
        case "typeat":   // as if keys were pressed in an app that does not say where, with the pointer resting here
            let n = (arg ?? "").split(separator: ",").compactMap { Double($0) }.map { CGFloat($0) }
            if n.count == 2 { typed(at: nil, pointer: CGPoint(x: n[0], y: n[1])) }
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
                halt(); thread = nil; swing = nil; resetStage(); lift(false); feet = to; stage(false); act = .rest; setPose(nil)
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

    /// The whole window while it covers the screen (the thread and the figure where they are), smaller. nil on
    /// the ground.
    func debugStageImage(scale: CGFloat = 0.5) -> CGImage? {
        guard let f = stageFrame, let layer = stageView?.layer else { return nil }
        stageView?.layoutSubtreeIfNeeded()
        guard let ctx = CGContext(data: nil, width: Int(f.width * scale), height: Int(f.height * scale), bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.setFillColor(NSColor(white: 0.9, alpha: 1).cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: f.width * scale, height: f.height * scale))
        ctx.scaleBy(x: scale, y: scale)
        layer.render(in: ctx)
        return ctx.makeImage()
    }

    /// Where it is and what it does, for the debug channel.
    var debugLine: String {
        "act=\(act) feet=\(Int(feet.x)),\(Int(feet.y)) ground=\(Int(ground(at: feet))) pose=\(pose?.rawValue ?? "-") left=\(facingLeft) pack=\(packID) away=\(engine.away) window=\(panel.map { "\(Int($0.frame.width))x\(Int($0.frame.height))" } ?? "-")\(stageFrame == nil ? "" : " staged")\(typing.map { " typing=\(Int($0.lowerBound))...\(Int($0.upperBound))" } ?? "")\(DeskTyping.allowed ? " asks" : "")\(act == .walk ? " to=\(Int(walkTo))" : "")\(web.map { " web=\($0.threads)\($0.lowering ? " down" : "") lean=\(String(format: "%.2f", $0.lean)) head=\(Int($0.p.x)),\(Int($0.p.y)) fixed=\(Int($0.anchor.x)),\(Int($0.anchor.y))" } ?? "")"
    }
}
