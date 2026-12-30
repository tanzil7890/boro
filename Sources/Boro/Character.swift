import AppKit
import SwiftUI
import Observation

// MARK: - Notch character
//
// A small companion that lives in the boro and reacts to what the Mac is doing (music, video,
// Claude Code, the Shelf, the calendar, a call or a meeting, being idle). The art comes from a "character pack": a
// folder with a manifest.json and its images / videos, loaded at runtime from
// ~/Library/Application Support/Boro/Characters/<pack>/. Boro ships five original packs in
// its Resources (Wisp, Dot, Bloom, Tot, Pip and Kit); other packs are personal and never part of the app bundle.
// The character can also leave the notch and live on the desktop: see DeskCharacter.swift.

enum CharacterState: String, CaseIterable, Identifiable, Codable {
    case idle, sleeping, music, movie, thinking, approval, finished, shelf, meeting, call, inMeeting
    var id: String { rawValue }

    var title: String {
        switch self {
        case .idle: "Idle"
        case .sleeping: "Sleeping"
        case .music: "Music playing"
        case .movie: "Movie playing"
        case .thinking: "Claude thinking"
        case .approval: "Claude needs approval"
        case .finished: "Claude finished"
        case .shelf: "File dropped on Shelf"
        case .meeting: "Meeting soon"
        case .call: "On a call"
        case .inMeeting: "In a meeting"
        }
    }

    var detail: String {
        switch self {
        case .idle: "Breathing slowly; every few seconds a little look around."
        case .sleeping: "After 10 minutes without mouse or keyboard input. Wakes when you come back."
        case .music: "Something is playing (not a video): bobs along with it."
        case .movie: "Cinema mode or a full-screen video: it fades away in a puff, then stays hidden so it never pulls focus."
        case .thinking: "Claude Code is working (prompt sent, tools running)."
        case .approval: "Claude Code is waiting for Allow or Deny. The usual buttons stay as they are."
        case .finished: "Claude Code finished: a happy hop, then back to idle."
        case .shelf: "A file landed on the Shelf: a happy look as it lands."
        case .meeting: "A calendar event starts within 5 minutes: a little watch badge."
        case .call: "A phone call is on (FaceTime, your iPhone's calls, WhatsApp and the like): it holds a phone to its ear."
        case .inMeeting: "A meeting is on (Zoom, Google Meet, Teams, Cal.com and the like): it puts a headset on."
        }
    }

    /// Highest first: approval > finished > thinking > call > in a meeting > movie > shelf drop > meeting soon >
    /// music > sleeping > idle. Claude Code still comes first during a call; a call beats a movie, so the
    /// character is not hidden by a shared video.
    static let priority: [CharacterState] = [.approval, .finished, .thinking, .call, .inMeeting, .movie, .shelf, .meeting, .music, .sleeping, .idle]
}

/// Which signals are true right now. `resolve` is pure so it can be checked headless.
struct CharacterSignals: Equatable {
    var approval = false
    var finished = false
    var thinking = false
    var movie = false
    var shelf = false
    var meeting = false
    var call = false
    var inMeeting = false
    var music = false
    var sleeping = false

    func has(_ s: CharacterState) -> Bool {
        switch s {
        case .approval: approval
        case .finished: finished
        case .thinking: thinking
        case .movie: movie
        case .shelf: shelf
        case .meeting: meeting
        case .call: call
        case .inMeeting: inMeeting
        case .music: music
        case .sleeping: sleeping
        case .idle: true
        }
    }

    var resolved: CharacterState { CharacterState.priority.first { has($0) } ?? .idle }
}

/// Everything a rig needs to draw one moment (the boro, the notch, the Touch Bar and the
/// Settings preview all use the same value, so they show the same pose).
struct CharacterFrame: Equatable {
    var state: CharacterState = .idle
    /// Idle only: the look-around moment (the pack's "idleAlt" art).
    var alt = false
    /// Movie: the poof has played and the character is hidden.
    var gone = false
    /// Changes every time a state is (re)entered, so entry animations replay.
    var serial = 0
    /// Stills only (Reduce motion, Low Power Mode).
    var stills = false
    /// Running Claude Code subagents (shadow clones).
    var clones = 0
    /// The shadow clones themselves (running, waiting for you, or done and about to go).
    var helpers: [CharacterClone] = []
    /// Out on the desktop only: a pose of the pack's "desktop" art (a `DeskPose`) shown in place of the state's art.
    var desk: String? = nil
}

// MARK: - Settings

struct CharacterPrefs: Codable, Equatable {
    /// On from the first run (as Wisp), until it is switched off in Settings.
    var enabled = true
    /// "" until a pack has been chosen once (then a personal pack, if one is installed, is picked).
    var packID = ""
    var reduceMotion = false
    var touchBar = true
    var clones = true
    /// The character leaves the notch and lives on the desktop (DeskCharacter.swift).
    var desktop = true
    /// What it does there when it is thrown: swing on its thread, or fly and bounce.
    var thrown = DeskThrow.thread
    /// Out there it steps aside from where you type (DeskTyping.swift).
    var clearOfTyping = true

    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = CharacterPrefs()
        func v<T: Decodable>(_ k: CodingKeys, _ def: T) -> T { (try? c.decodeIfPresent(T.self, forKey: k)) ?? def }
        enabled = v(.enabled, d.enabled)
        packID = v(.packID, d.packID)
        reduceMotion = v(.reduceMotion, d.reduceMotion)
        touchBar = v(.touchBar, d.touchBar)
        clones = v(.clones, d.clones)
        desktop = v(.desktop, d.desktop)
        thrown = v(.thrown, d.thrown)
        clearOfTyping = v(.clearOfTyping, d.clearOfTyping)
    }
}

// MARK: - Packs

/// One piece of art for a state. Sizes are points in the 124 x 120 character box.
struct CharacterMedia {
    enum Source: Equatable { case file(URL) }
    var still: Source?
    var stillHeight: CGFloat = 104
    var stillBottom: CGFloat = 0
    var video: URL?
    var videoHeight: CGFloat = 116
    var videoBottom: CGFloat = 0
    /// The video was made on black (no alpha): it is shown on black with soft edges, and only
    /// on a dark boro.
    var videoOnBlack = true
    /// A pose for the desktop: it is drawn at the size of this still (the idle one), about the same middle. Its
    /// own picture may be larger than that one, for a pose that needs the room.
    var sizedLike: Source?
}

/// How a pack's shadow clones arrive and leave: a puff of smoke (the default), rising blue
/// wisps ("foxfire"), or small copies that split off in a dusting of specks ("flour").
enum CloneEffect: String, CaseIterable {
    case smoke, foxfire, flour
}

final class CharacterPack: Identifiable {
    let id: String
    let name: String
    let summary: String
    let credit: String
    let folder: URL?
    /// Keys: CharacterState raw values plus "idleAlt".
    let media: [String: CharacterMedia]
    /// Small chest-up stills for the Touch Bar (optional; falls back to `media`).
    let compact: [String: CharacterMedia.Source]
    /// Entrance and exit of this pack's shadow clones.
    let cloneEffect: CloneEffect
    /// The part of a still that the closed pill shows as a clone's round face: a unit rectangle
    /// from the top left of the Touch Bar idle still (the idle still if the pack has none).
    let face: CGRect
    /// Art for the desktop, by `DeskPose` name (optional; a pose that is missing shows the state's art).
    let desk: [String: CharacterMedia.Source]
    /// How it gets along on the desktop.
    let gait: DeskGait
    /// Where its thread ends in a pose for the desktop, by `DeskPose` name: a point of that still, from 0 to 1 from
    /// its top left (the hand that holds the thread). A pose without one hangs by the top of the idle art.
    let grips: [String: CGPoint]
    /// The upper middle of the still, where a chest-up portrait has its face.
    static let defaultFace = CGRect(x: 0.18, y: 0.02, width: 0.64, height: 0.6)
    private var cache: [String: CGImage] = [:]

    init(id: String, name: String, summary: String, credit: String, folder: URL?,
         media: [String: CharacterMedia], compact: [String: CharacterMedia.Source], cloneEffect: CloneEffect = .smoke,
         face: CGRect = CharacterPack.defaultFace, desk: [String: CharacterMedia.Source] = [:], gait: DeskGait = .walk,
         grips: [String: CGPoint] = [:]) {
        self.id = id; self.name = name; self.summary = summary; self.credit = credit
        self.folder = folder; self.media = media; self.compact = compact; self.cloneEffect = cloneEffect
        self.face = face; self.desk = desk; self.gait = gait; self.grips = grips
    }

    /// Ships with Boro (Wisp, Dot, Bloom, Tot, Pip and Kit, in the app's Resources).
    var isBuiltIn: Bool { id.hasPrefix("builtin:") }

    /// Art for a state, with sensible fallbacks (shelf -> finished, meeting -> idle, ...).
    func media(for state: CharacterState, alt: Bool) -> CharacterMedia? {
        if state == .idle && alt, let m = media["idleAlt"] { return m }
        if let m = media[state.rawValue] { return m }
        switch state {
        case .shelf: return media["finished"] ?? media["idle"]
        case .meeting, .call, .inMeeting, .sleeping, .finished, .approval, .thinking, .music: return media["idle"]
        default: return nil
        }
    }

    func compactSource(for state: CharacterState, alt: Bool) -> CharacterMedia.Source? {
        if state == .idle && alt, let s = compact["idleAlt"] { return s }
        if let s = compact[state.rawValue] { return s }
        if state == .shelf { return compact["finished"] }
        if state == .meeting { return compact["idle"] }
        // On a call and in a meeting the whole still is shown when the pack has one (its phone or headset is on it).
        if state == .call || state == .inMeeting, media[state.rawValue] == nil { return compact["idle"] }
        return nil
    }

    @MainActor func image(_ source: CharacterMedia.Source) -> CGImage? {
        switch source {
        case .file(let u):
            if let c = cache[u.path] { return c }
            let img = NSImage(contentsOf: u)?.cgImage(forProposedRect: nil, context: nil, hints: nil)
            if let img { cache[u.path] = img }
            return img
        }
    }

    /// Small avatar for pickers (the idle still).
    @MainActor var avatar: CGImage? {
        guard let s = media["idle"]?.still else { return nil }
        return image(s)
    }
}

/// Reads manifest.json packs. A manifest looks like:
///
///     { "name": "My Pet", "description": "...", "credit": "...",
///       "states": { "idle": { "still": "art/idle.png", "height": 112 },
///                   "idleAlt": { "still": "art/look.png", "height": 104 },
///                   "music": { "still": "art/run.png", "height": 76, "bottom": 16,
///                              "video": "video/run.mp4", "videoHeight": 116, "videoOnBlack": true }, ... },
///       "touchBar": { "idle": "art/small-idle.png", ... },
///       "clones": { "effect": "smoke" },
///       "face": [0.18, 0.02, 0.64, 0.6],
///       "desktop": { "gait": "walk", "walkA": "art/step1.png", "walkB": "art/step2.png", "drag": "art/held.png", ... } }
///
/// "clones" is optional: how the pack's shadow clones (one per running Claude Code subagent)
/// appear and leave. "effect" is "smoke" (the default), "foxfire" or "flour".
///
/// "face" is optional: the part of the Touch Bar idle still (the idle still if there is none)
/// that the closed pill shows as a clone's round face, as [x, y, width, height] from 0 to 1,
/// measured from the top left. Left out, it is the upper middle of the still.
///
/// "desktop" is optional: stills for when the character is out on the desktop, by `DeskPose` name (walkA,
/// walkB, drag, perk, boop, sit, lookLeft, lookRight, fall, land, yawn, slump, hello, sleep, carry; and on its
/// thread: reach, swing, swingB, lower), drawn at the size of the idle still, about the same middle (a picture may
/// be larger than the idle one, for a pose that needs the room). "gait" is how it gets along: "walk" (the
/// default), "trot", "float", "bounce" or "tumble". "grips" says where the thread ends in a pose, by pose name:
/// [x, y] from 0 to 1 from the top left of that still (the hand that holds the thread); without it, the pose
/// hangs by the top of the idle art. A pack without "desktop" still goes out: it shows the art of its states.
///
/// Every path must stay inside the pack folder. Unknown keys are ignored.
enum CharacterManifest {
    static let imageTypes: Set<String> = ["png", "jpg", "jpeg", "heic", "tiff", "gif"]
    static let videoTypes: Set<String> = ["mp4", "mov", "m4v"]
    static let keys: Set<String> = Set(CharacterState.allCases.map(\.rawValue)).union(["idleAlt"])

    /// `builtIn`: a pack bundled in the app (id "builtin:<folder>"); otherwise a personal pack.
    static func load(folder: URL, builtIn: Bool = false) -> CharacterPack? {
        let url = folder.appendingPathComponent("manifest.json")
        guard let data = try? Data(contentsOf: url), data.count < 256 * 1024 else { return nil }
        return parse(data, folder: folder, builtIn: builtIn)
    }

    static func parse(_ data: Data, folder: URL, builtIn: Bool = false) -> CharacterPack? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let states = obj["states"] as? [String: Any] else { return nil }
        let root = folder.standardizedFileURL.resolvingSymlinksInPath()
        func file(_ any: Any?, _ types: Set<String>) -> URL? {
            guard let rel = any as? String, !rel.isEmpty, !rel.hasPrefix("/") else { return nil }
            let u = root.appendingPathComponent(rel).standardizedFileURL.resolvingSymlinksInPath()
            guard u.path.hasPrefix(root.path + "/"), types.contains(u.pathExtension.lowercased()),
                  FileManager.default.fileExists(atPath: u.path) else { return nil }
            return u
        }
        func num(_ any: Any?, _ def: CGFloat) -> CGFloat {
            guard let n = any as? NSNumber else { return def }
            return CGFloat(min(max(n.doubleValue, 0), 240))
        }
        var media: [String: CharacterMedia] = [:]
        for (k, v) in states where keys.contains(k) {
            guard let d = v as? [String: Any] else { continue }
            var m = CharacterMedia()
            m.still = file(d["still"], imageTypes).map { .file($0) }
            m.stillHeight = num(d["height"], 104)
            m.stillBottom = num(d["bottom"], 0)
            m.video = file(d["video"], videoTypes)
            m.videoHeight = num(d["videoHeight"], m.stillHeight)
            m.videoBottom = num(d["videoBottom"], 0)
            m.videoOnBlack = (d["videoOnBlack"] as? Bool) ?? true
            if m.still != nil || m.video != nil { media[k] = m }
        }
        guard media["idle"] != nil else { return nil }   // idle is the one state every pack needs
        var compact: [String: CharacterMedia.Source] = [:]
        for (k, v) in (obj["touchBar"] as? [String: Any]) ?? [:] where keys.contains(k) {
            if let u = file(v, imageTypes) { compact[k] = .file(u) }
        }
        let name = (obj["name"] as? String).map { String($0.prefix(40)) } ?? folder.lastPathComponent
        var desk: [String: CharacterMedia.Source] = [:]
        let desktop = (obj["desktop"] as? [String: Any]) ?? [:]
        for pose in DeskPose.allCases { if let u = file(desktop[pose.rawValue], imageTypes) { desk[pose.rawValue] = .file(u) } }
        var grips: [String: CGPoint] = [:]
        for (k, v) in (desktop["grips"] as? [String: Any]) ?? [:] where DeskPose(rawValue: k) != nil {
            if let g = (v as? [NSNumber])?.map({ CGFloat($0.doubleValue) }), g.count == 2, g.allSatisfy({ $0 >= 0 && $0 <= 1 }) { grips[k] = CGPoint(x: g[0], y: g[1]) }
        }
        var face = CharacterPack.defaultFace
        if let f = (obj["face"] as? [NSNumber])?.map({ CGFloat($0.doubleValue) }), f.count == 4, f.allSatisfy({ $0 >= 0 && $0 <= 1 }),
           f[2] >= 0.05, f[3] >= 0.05, f[0] + f[2] <= 1.0001, f[1] + f[3] <= 1.0001 {
            face = CGRect(x: f[0], y: f[1], width: f[2], height: f[3])
        }
        return CharacterPack(id: (builtIn ? "builtin:" : "pack:") + folder.lastPathComponent, name: name,
                             summary: String((obj["description"] as? String ?? "").prefix(200)),
                             credit: String((obj["credit"] as? String ?? "").prefix(200)),
                             folder: folder, media: media, compact: compact,
                             cloneEffect: ((obj["clones"] as? [String: Any])?["effect"] as? String).flatMap(CloneEffect.init(rawValue:)) ?? .smoke,
                             face: face, desk: desk, gait: (desktop["gait"] as? String).flatMap(DeskGait.init(rawValue:)) ?? .walk, grips: grips)
    }
}

@Observable @MainActor
final class CharacterLibrary {
    static let shared = CharacterLibrary()
    private(set) var packs: [CharacterPack] = []

    /// Folders in Contents/Resources/Characters, in picker order. The first is the default.
    nonisolated static let bundled = ["wisp", "dot", "bloom", "tot", "pip", "kit"]
    /// The character that is selected until another one is picked.
    nonisolated static let defaultID = "builtin:" + bundled[0]

    static var folder: URL { Env.supportDir.appendingPathComponent("Characters", isDirectory: true) }

    private init() { reload() }

    func reload() {
        var list: [CharacterPack] = []
        let fm = FileManager.default
        // Built-in packs bundled in the app, in picker order.
        if let res = Bundle.main.resourceURL?.appendingPathComponent("Characters", isDirectory: true) {
            for name in Self.bundled {
                if let p = CharacterManifest.load(folder: res.appendingPathComponent(name, isDirectory: true), builtIn: true) { list.append(p) }
            }
        }
        if let dirs = try? fm.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) {
            for d in dirs.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                if let p = CharacterManifest.load(folder: d) { list.append(p) }
            }
        }
        packs = list
    }

    func pack(_ id: String) -> CharacterPack? { packs.first { $0.id == id } }

    /// A pack to show where none is selected (previews, debug renders): the default, else the
    /// first one installed. Nil only when the app has no character art at all.
    var fallback: CharacterPack? { pack(Self.defaultID) ?? packs.first }

    /// Saved settings can name a built-in character that this version no longer ships. It is
    /// replaced by the default; personal packs and built-ins that are still here are left alone
    /// (nil). `available`: the ids of the packs that are installed now.
    nonisolated static func replacement(for id: String, available: [String]) -> String? {
        guard id.hasPrefix("builtin:"), !available.contains(id), available.contains(defaultID) else { return nil }
        return defaultID
    }

    /// The character settings to start with, when they have to change (nil: they stay as saved).
    /// First run: the character is on, as the built-in default (Wisp) or as a personal pack if
    /// one is installed (it was put there on purpose). Later runs: a built-in character from an
    /// earlier version that is gone becomes the default, and on or off stays as it was.
    /// `available`: the ids of the packs that are installed now, built-in ones first.
    nonisolated static func startingPrefs(_ saved: CharacterPrefs, available: [String]) -> CharacterPrefs? {
        var c = saved
        if c.packID.isEmpty {
            if let personal = available.first(where: { !$0.hasPrefix("builtin:") }) {
                c.packID = personal
                c.enabled = true
            } else {
                c.packID = defaultID
            }
        } else if let id = replacement(for: c.packID, available: available) {
            c.packID = id
        } else {
            return nil
        }
        return c
    }

    func openFolder() {
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        NSWorkspace.shared.open(Self.folder)
    }
}

// MARK: - Engine (real signals -> state)

@Observable @MainActor
final class CharacterEngine {
    static let shared = CharacterEngine()

    private(set) var frame = CharacterFrame() { didSet { if hidden != frame.gone { hidden = frame.gone } } }
    /// `frame.gone`, kept apart so views that only ask `showing` (the whole boro) are not
    /// invalidated by every pose change; the rig and the indicator follow `frame` themselves.
    private(set) var hidden = false
    /// Settings preview: a state shown on the real boro for a short while.
    private(set) var override: CharacterState?
    @ObservationIgnored private var overrideUntil = Date.distantPast

    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var sessions: [String: Date] = [:]
    @ObservationIgnored private var clones = CloneTracker()
    @ObservationIgnored private var finishedUntil = Date.distantPast
    @ObservationIgnored private var shelfUntil = Date.distantPast
    @ObservationIgnored private var goneTask: Task<Void, Never>?
    @ObservationIgnored private var idleTicks = 0
    @ObservationIgnored private var wasOff = false
    @ObservationIgnored private var fullscreenCache: (at: Date, value: Bool) = (.distantPast, false)
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    /// Screens asleep: rigs pause their videos and animations.
    private(set) var screensAsleep = false
    /// Shadow clones take over Home's cards area. Goes false a moment after the last clone
    /// leaves, so its poof can play before the cards come back. Kept apart from `frame` so the
    /// boro only re-lays out when this flips.
    private(set) var clonesShowing = false
    @ObservationIgnored private var cloneCellsTask: Task<Void, Never>?
    /// Last thing shown on the Shelf (for the Touch Bar line).
    private(set) var lastShelfName = ""

    var prefs: CharacterPrefs { AppSettings.shared.prefs.character }
    var pack: CharacterPack? { prefs.enabled ? CharacterLibrary.shared.pack(prefs.packID) : nil }
    /// The character is on and has art.
    var active: Bool { pack != nil }
    /// The character is out on the desktop (DeskCharacter.swift): the notch has none meanwhile.
    private(set) var away = false
    /// Visible in the notch right now (on, not hidden by a movie, not out on the desktop).
    var showing: Bool { active && !hidden && !away }

    /// The desktop character left the notch, or came back into it (then it arrives like a new state).
    func setAway(_ on: Bool) {
        guard on != away else { return }
        withAnimation(BoroModel.openSpring) { away = on }
        if !on { frame.serial &+= 1 }
    }

    var stills: Bool { prefs.reduceMotion || Look.shared.reduceMotion || ProcessInfo.processInfo.isLowPowerModeEnabled }

    func start() {
        pickDefaultPack()
        CallWatch.shared.start()
        let t = Timer(timeInterval: 1, repeats: true) { _ in MainActor.assumeIsolated { CharacterEngine.shared.tick() } }
        t.tolerance = 0.3
        RunLoop.main.add(t, forMode: .common)
        timer = t
        let ws = NSWorkspace.shared.notificationCenter
        observers.append(ws.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { CharacterEngine.shared.screensAsleep = true }
        })
        observers.append(ws.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { CharacterEngine.shared.screensAsleep = false; CharacterEngine.shared.tick() }
        })
        tick()
    }

    /// Picks the pack on the first run, and moves on from a built-in character that is gone
    /// (see `CharacterLibrary.startingPrefs`).
    private func pickDefaultPack() {
        var p = AppSettings.shared.prefs
        guard let c = CharacterLibrary.startingPrefs(p.character, available: CharacterLibrary.shared.packs.map(\.id)) else { return }
        p.character = c
        AppSettings.shared.prefs = p
    }

    // MARK: Events from Boro

    func claude(event: String, session: String, msg: [String: Any]) {
        let key = session.isEmpty ? "-" : session
        let now = Date()
        let clonesBefore = clones.count
        clones.handle(event: event, session: key, msg: msg, now: now)
        if clones.hasLeaving {
            // A finished clone leaves after its done moment: tick then, not on the next second.
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(CloneTracker.doneHold + 0.05))
                self?.tick()
            }
        }
        switch event {
        case "UserPromptSubmit", "PreToolUse", "PostToolUse", "PostToolUseFailure", "PermissionRequest", "PreCompact":
            sessions[key] = now
        case "Stop":
            // A Stop that carries agent_id is a subagent finishing, not the turn.
            guard (msg["agent_id"] as? String ?? "").isEmpty else { break }
            sessions[key] = nil
            finishedUntil = now.addingTimeInterval(3.2)
        case "StopFailure", "SessionEnd":
            sessions[key] = nil
            if event == "StopFailure" { DeskCharacter.shared.workFailed() }
        case "Notification":
            // Waiting for the user's next prompt: no longer thinking.
            if msg["notification_type"] as? String == "idle_prompt" { sessions[key] = nil }
        case "SubagentStart":
            sessions[key] = now
        case "SubagentStop":
            break
        default:
            if clones.count == clonesBefore { return }
        }
        tick()
    }

    func shelfDropped(name: String) {
        lastShelfName = name
        shelfUntil = Date().addingTimeInterval(2.2)
        tick()
    }

    /// Settings preview: play a state on the real boro for `seconds` (nil ends it).
    func preview(_ s: CharacterState?, seconds: TimeInterval = 12) {
        override = s
        overrideUntil = s == nil ? .distantPast : Date().addingTimeInterval(seconds)
        if s == .finished { finishedUntil = .distantPast }
        tick(force: s != nil)
    }

    // MARK: State

    func signals(now: Date = Date()) -> CharacterSignals {
        // Sessions that went quiet for 10 minutes are over (a crashed Claude Code must not keep him busy).
        sessions = sessions.filter { now.timeIntervalSince($0.value) < 600 }
        clones.expire(now: now)
        let model = BoroModel.shared
        // The Done celebration plays in the pill first; the character's happy hop follows it.
        if finishedUntil > now, model.celebration != nil { finishedUntil = max(finishedUntil, now.addingTimeInterval(2.5)) }
        var s = CharacterSignals()
        s.approval = !model.permissions.isEmpty
        s.finished = finishedUntil > now
        s.thinking = !sessions.isEmpty
        s.movie = movieNow(now)
        s.shelf = shelfUntil > now
        if let start = CalendarService.shared.nextStart {
            let left = start.timeIntervalSince(now)
            s.meeting = left > 0 && left <= 300
        }
        let talk = CallWatch.shared.current(now: now)
        s.call = talk == .call
        s.inMeeting = talk == .meeting
        let np = NowPlaying.shared
        s.music = np.isPlaying && np.bundleID != Bundle.main.bundleIdentifier && !s.movie
        s.sleeping = Self.secondsSinceInput() > 600
        return s
    }

    /// Clones ("session/agent_id") whose subagent is waiting on a permission request.
    private func askingClones() -> Set<String> {
        Set(BoroModel.shared.permissions.compactMap { p in p.agentID.isEmpty ? nil : (p.session.isEmpty ? "-" : p.session) + "/" + p.agentID })
            .union(demoAsking)
    }

    // MARK: Shadow clones demo (Settings)

    @ObservationIgnored private var demoAsking: Set<String> = []
    @ObservationIgnored private var demoTask: Task<Void, Never>?
    /// The Shadow Clones demo is playing on the notch.
    private(set) var clonesDemo = false

    /// Settings: plays the Shadow Clones on the real notch (boro, pill, Touch Bar) with made-up
    /// agents: four arrive, one needs you and is answered, then they finish and leave.
    func playClonesDemo() {
        demoTask?.cancel()
        let s = "boro-demo"
        let ev: (String, String?, String) -> Void = { [weak self] e, id, type in
            var m: [String: Any] = ["agent_type": type]
            if let id { m["agent_id"] = id }
            self?.clones.handle(event: e, session: s, msg: m, now: Date())
        }
        clonesDemo = true
        demoTask = Task { [weak self] in
            guard let self else { return }
            let steps: [(Double, () -> Void)] = [
                (0, { ev("SubagentStart", "d1", "Explore"); ev("SubagentStart", "d2", "Plan") }),
                (0.7, { ev("SubagentStart", "d3", "my-plugin:code-reviewer") }),
                (1.5, { ev("SubagentStart", "d4", "general-purpose") }),
                (3, { self.demoAsking = [s + "/d2"] }),
                (6, { self.demoAsking = [] }),
                (7, { ev("SubagentStop", "d1", "Explore") }),
                (9, { ev("SubagentStop", "d3", "") }),
                (10.5, { ev("Stop", nil, "") }),
            ]
            var at = 0.0
            for (t, step) in steps {
                try? await Task.sleep(for: .seconds(t - at)); at = t
                if Task.isCancelled { break }
                step(); self.tick()
            }
            if !Task.isCancelled { try? await Task.sleep(for: .seconds(CloneTracker.doneHold + 0.1)) }
            ev("SessionEnd", nil, ""); self.demoAsking = []; self.clonesDemo = false; self.tick()
        }
    }

    /// Made-up helpers that stay as they are (for pictures; the debug channel's `clones-fake`): each is a name and
    /// "working", "asking" or "done". None ends them.
    func fakeClones(_ list: [(type: String, status: String)]) {
        demoTask?.cancel()
        let s = "boro-fake", now = Date()
        clones.handle(event: "SessionEnd", session: s, msg: [:], now: now)
        demoAsking = []
        clonesDemo = !list.isEmpty
        for (i, c) in list.enumerated() {
            let id = "f\(i + 1)"
            clones.handle(event: "SubagentStart", session: s, msg: ["agent_type": c.type, "agent_id": id], now: now)
            if c.status == "asking" { demoAsking.insert(s + "/" + id) }
            if c.status == "done" { clones.handle(event: "SubagentStop", session: s, msg: ["agent_type": c.type, "agent_id": id], now: now) }
        }
        tick()
    }

    static let videoApps: Set<String> = ["com.apple.QuickTimePlayerX", "com.apple.TV", "org.videolan.vlc", "com.colliderli.iina",
                                         "io.mpv", "com.netflix.Netflix", "com.firecore.infuse", "com.apple.Photos"]
    static let browsers: Set<String> = ["com.apple.Safari", "com.google.Chrome", "company.thebrowser.Browser", "org.mozilla.firefox",
                                        "com.microsoft.edgemac", "com.brave.Browser", "com.operasoftware.Opera", "com.vivaldi.Vivaldi"]

    private func movieNow(_ now: Date) -> Bool {
        let cinema = ChromeAmbilight.shared
        if AppSettings.shared.prefs.cinemaExtension && cinema.connected && cinema.playing { return true }
        let np = NowPlaying.shared
        guard np.isPlaying else { return false }
        if Self.videoApps.contains(np.bundleID) { return true }
        // A browser playing something with a full-screen window in front: a video (YouTube etc.).
        if Self.browsers.contains(np.bundleID) {
            if now.timeIntervalSince(fullscreenCache.at) > 2 { fullscreenCache = (now, Self.frontAppIsFullScreen(np.bundleID)) }
            return fullscreenCache.value
        }
        return false
    }

    /// The front app is `bundleID` and one of its windows covers a whole screen. Window bounds
    /// need no permission (titles would, and are not read).
    static func frontAppIsFullScreen(_ bundleID: String) -> Bool {
        guard let front = NSWorkspace.shared.frontmostApplication, front.bundleIdentifier == bundleID else { return false }
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return false }
        let screens = NSScreen.screens.map(\.frame.size)
        for w in list where (w[kCGWindowOwnerPID as String] as? pid_t) == front.processIdentifier {
            guard (w[kCGWindowLayer as String] as? Int) == 0,
                  let b = w[kCGWindowBounds as String] as? [String: CGFloat],
                  let width = b["Width"], let height = b["Height"] else { continue }
            if screens.contains(where: { abs($0.width - width) < 2 && abs($0.height - height) < 2 }) { return true }
        }
        return false
    }

    static func secondsSinceInput() -> Double {
        guard let any = CGEventType(rawValue: ~0) else { return 0 }
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: any)
    }

    func tick(force: Bool = false) {
        guard active else {
            // Off: nothing changes from second to second, so only a switch-off does any work.
            let reset = frame.state != .idle || frame.gone
            if reset || !wasOff || CharacterTouchBar.shared.previewing {
                if reset { frame = CharacterFrame() }
                wasOff = true
                CharacterTouchBar.shared.update()
                DeskCharacter.shared.think()
            }
            return
        }
        wasOff = false
        let now = Date()
        if override != nil && overrideUntil <= now { override = nil }
        let real = signals(now: now).resolved
        let next = override ?? real
        var f = frame
        f.stills = stills
        f.clones = prefs.clones ? min(clones.count, 99) : 0
        f.helpers = prefs.clones ? clones.clones(asking: askingClones()) : []
        if next != f.state || force {
            f.state = next
            f.serial &+= 1
            f.gone = false
            f.alt = false
            idleTicks = 0
            goneTask?.cancel()
            if next == .movie {
                let delay = f.stills ? 0.05 : 1.45
                goneTask = Task { [weak self] in
                    try? await Task.sleep(for: .seconds(delay))
                    guard !Task.isCancelled, let self, self.frame.state == .movie else { return }
                    withAnimation(BoroModel.closeSpring) { self.frame.gone = true }
                    CharacterTouchBar.shared.update()
                }
            }
        } else if next == .idle {
            // The second idle pose for about 3 of every 8 seconds.
            idleTicks += 1
            f.alt = idleTicks % 8 >= 5
        }
        if f != frame {
            withAnimation(BoroModel.openSpring) { frame = f }
            CharacterTouchBar.shared.update()
        }
        updateCloneCells()
        DeskCharacter.shared.think()
    }

    private func updateCloneCells() {
        let want = !frame.gone && !frame.helpers.isEmpty
        if want {
            cloneCellsTask?.cancel(); cloneCellsTask = nil
            if !clonesShowing { withAnimation(BoroModel.openSpring) { clonesShowing = true } }
        } else if clonesShowing && cloneCellsTask == nil {
            cloneCellsTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(1.1))
                guard !Task.isCancelled, let self else { return }
                self.cloneCellsTask = nil
                if self.frame.gone || self.frame.helpers.isEmpty { withAnimation(.easeInOut(duration: 0.45)) { self.clonesShowing = false } }
            }
        }
    }

}

// MARK: - Shadow clones

/// Running Claude Code subagents, one entry per agent per session (the shadow clones). Fed by the
/// hook events (https://code.claude.com/docs/en/hooks): SubagentStart and SubagentStop carry
/// `agent_id` and `agent_type`; tool events from inside a subagent carry them too and count as a
/// sign of life. A clone that finished stays for a moment as "done" before it goes.
struct CloneTracker {
    struct Agent: Equatable {
        var session: String
        var id: String
        /// agent_type ("Explore", "general-purpose", "my-plugin:reviewer", ...), may be empty.
        var type: String
        var started: Date
        var seen: Date
        /// Order of arrival (stable tint and position).
        var ordinal: Int
    }
    /// No word from an agent for this long: its SubagentStop was missed (Claude Code quit, hook
    /// timed out), so the clone goes. Long Read/Grep runs send no hooked events, hence the margin.
    static let quietExpiry: TimeInterval = 20 * 60
    /// A finished clone shows "done" (a hop) this long before it poofs.
    static let doneHold: TimeInterval = 1.3
    private(set) var agents: [String: Agent] = [:]
    /// Finished clones still showing "done", until the given time.
    private(set) var leaving: [String: (agent: Agent, until: Date)] = [:]
    private var arrivals = 0
    var count: Int { agents.count }
    var hasLeaving: Bool { !leaving.isEmpty }

    mutating func handle(event: String, session: String, msg: [String: Any], now: Date) {
        let id = (msg["agent_id"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let type = msg["agent_type"] as? String ?? ""
        switch event {
        case "SubagentStart":
            // Also fires when a subagent is resumed: same id, same clone.
            let aid = id ?? UUID().uuidString
            let key = session + "/" + aid
            if let a = agents[key] {
                agents[key]?.seen = now
                if a.type.isEmpty { agents[key]?.type = type }
            } else {
                let back = leaving.removeValue(forKey: key)?.agent
                arrivals += 1
                agents[key] = Agent(session: session, id: aid, type: type.isEmpty ? back?.type ?? "" : type,
                                    started: back?.started ?? now, seen: now, ordinal: back?.ordinal ?? arrivals)
            }
        case "SubagentStop":
            // Claude Code's own internal agents (prompt suggestions, /btw) stop without a start:
            // an unknown id is ignored. Without any id, the oldest clone of the session goes.
            if let id { finish(session + "/" + id, now: now) }
            else if let k = agents.filter({ $0.value.session == session }).min(by: { $0.value.started < $1.value.started })?.key { finish(k, now: now) }
        case "Stop":
            if let id { finish(session + "/" + id, now: now); return }
            // The main turn ended. Background subagents may still run (listed in background_tasks):
            // keep that many of the most recently active clones, the rest are done.
            let running = (msg["background_tasks"] as? [[String: Any]] ?? []).filter {
                $0["type"] as? String == "subagent" && !["completed", "failed", "killed", "stopped", "done"].contains($0["status"] as? String ?? "")
            }.count
            let mine = agents.filter { $0.value.session == session }.sorted { $0.value.seen > $1.value.seen }
            for (k, _) in mine.dropFirst(running) { finish(k, now: now) }
        case "StopFailure", "SessionEnd":
            // Gone without a celebration.
            agents = agents.filter { $0.value.session != session }
            leaving = leaving.filter { $0.value.agent.session != session }
        case "Notification":
            // idle_prompt only fires once no background agent is still running.
            if msg["notification_type"] as? String == "idle_prompt" {
                for k in agents.keys where agents[k]?.session == session { finish(k, now: now) }
            }
        default:
            if let id, agents[session + "/" + id] != nil {
                agents[session + "/" + id]?.seen = now
                if !type.isEmpty, agents[session + "/" + id]?.type.isEmpty == true { agents[session + "/" + id]?.type = type }
            }
        }
    }

    private mutating func finish(_ key: String, now: Date) {
        guard let a = agents.removeValue(forKey: key) else { return }
        leaving[key] = (a, now.addingTimeInterval(Self.doneHold))
    }

    mutating func expire(now: Date) {
        agents = agents.filter { now.timeIntervalSince($0.value.seen) < Self.quietExpiry }
        leaving = leaving.filter { $0.value.until > now }
    }

    /// The clones to draw, oldest first. `asking`: keys ("session/agent_id") with a pending
    /// permission request.
    func clones(asking: Set<String>) -> [CharacterClone] {
        let live = agents.map { k, a in CharacterClone(key: k, label: Self.label(a.type), phase: asking.contains(k) ? .needsYou : .working, ordinal: a.ordinal) }
        let done = leaving.map { k, l in CharacterClone(key: k, label: Self.label(l.agent.type), phase: .done, ordinal: l.agent.ordinal) }
        return (live + done).sorted { $0.ordinal < $1.ordinal }
    }

    /// A short label from agent_type: "my-plugin:code-reviewer" -> "Code reviewer",
    /// "general-purpose" or nothing -> "Helper".
    static func label(_ type: String) -> String {
        var t = type.split(separator: ":").last.map(String.init) ?? ""
        t = t.replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "_", with: " ").trimmingCharacters(in: .whitespaces)
        if t.isEmpty || t.lowercased() == "general purpose" { return "Helper" }
        if t.count > 14 { t = String(t.prefix(13)).trimmingCharacters(in: .whitespaces) + "\u{2026}" }
        return t.prefix(1).uppercased() + t.dropFirst()
    }
}

/// One shadow clone as the rigs draw it.
struct CharacterClone: Equatable, Identifiable {
    enum Phase: String { case working, needsYou, done }
    var key: String
    var label: String
    var phase: Phase
    var ordinal: Int
    var id: String { key }
}

// MARK: - Self test (`Boro --character-selftest`: prints results and exits, shows nothing)

@MainActor
enum CharacterSelfTest {
    static func run() -> Never {
        var lines: [String] = [], failures = 0
        func check(_ name: String, _ ok: Bool) { lines.append((ok ? "PASS " : "FAIL ") + name); if !ok { failures += 1 } }
        var s = CharacterSignals()
        check("nothing -> idle", s.resolved == .idle)
        s.sleeping = true; check("sleeping", s.resolved == .sleeping)
        s.music = true; check("music beats sleeping", s.resolved == .music)
        s.meeting = true; check("meeting beats music", s.resolved == .meeting)
        s.shelf = true; check("shelf beats meeting", s.resolved == .shelf)
        s.movie = true; check("movie beats shelf", s.resolved == .movie)
        s.inMeeting = true; check("in a meeting beats a movie", s.resolved == .inMeeting)
        s.call = true; check("a call beats a meeting", s.resolved == .call)
        s.thinking = true; check("thinking beats a call", s.resolved == .thinking)
        s.finished = true; check("finished beats thinking", s.resolved == .finished)
        s.approval = true; check("approval beats everything", s.resolved == .approval)
        check("priority covers every state", Set(CharacterState.priority) == Set(CharacterState.allCases))
        // On a call, in a meeting: which recording apps count, and how the reading is steadied.
        func talk(_ bundle: String, _ path: String = "") -> TalkKind { TalkRules.kind(bundle: bundle, path: path) }
        check("talk: FaceTime and the iPhone's calls are a call", talk("com.apple.FaceTime") == .call && talk("com.apple.mobilephone") == .call
              && talk("com.apple.avconferenced", "/usr/libexec/avconferenced") == .call && talk("", "/usr/libexec/avconferenced") == .call)
        check("talk: WhatsApp is a call", talk("net.whatsapp.WhatsApp") == .call)
        check("talk: Zoom, Teams and Slack are a meeting", talk("us.zoom.xos") == .meeting && talk("com.microsoft.teams2") == .meeting
              && talk("com.tinyspeck.slackmacgap.helper") == .meeting)
        check("talk: a browser is a meeting (Google Meet, Cal.com)", talk("com.google.Chrome.helper") == .meeting && talk("com.apple.WebKit.GPU") == .meeting
              && talk("com.brave.Browser.helper") == .meeting)
        check("talk: dictation, recorders and voice assistants are neither", talk("com.apple.QuickTimePlayerX") == .none && talk("com.openai.chat") == .none
              && talk("com.apple.CoreSpeech", "/System/Library/PrivateFrameworks/CoreSpeech.framework/corespeechd") == .none && talk("") == .none)
        check("talk: an app whose id only starts alike does not count", talk("us.zoomies.app") == .none && talk("com.google.ChromeRemoteDesktop") == .none)
        check("talk: a call wins over a meeting", TalkRules.kind(recording: [("com.google.Chrome.helper", ""), ("com.apple.avconferenced", "")]) == .call)
        check("talk: nothing recording -> nothing", TalkRules.kind(recording: []) == .none)
        var tt = TalkTracker(); let c0 = Date()
        check("talk: a moment of microphone is not a call yet", tt.update(raw: .call, camera: false, now: c0) == .none
              && tt.update(raw: .call, camera: false, now: c0 + 1) == .none)
        check("talk: after two seconds it is", tt.update(raw: .call, camera: false, now: c0 + 2.1) == .call && tt.since != nil)
        check("talk: a short mute keeps it", tt.update(raw: .none, camera: false, now: c0 + 10) == .call && tt.update(raw: .none, camera: false, now: c0 + 14) == .call)
        check("talk: and the microphone coming back starts no new call", tt.update(raw: .call, camera: false, now: c0 + 15) == .call
              && tt.since.map { abs($0.timeIntervalSince(c0 + 2.1)) < 0.01 } == true)
        check("talk: six seconds of silence end it", tt.update(raw: .none, camera: false, now: c0 + 20) == .call
              && tt.update(raw: .none, camera: false, now: c0 + 26.1) == .none && tt.since == nil)
        var tm = TalkTracker()
        _ = tm.update(raw: .meeting, camera: true, now: c0); _ = tm.update(raw: .meeting, camera: true, now: c0 + 3)
        check("talk: muted with the camera on, the meeting goes on", tm.update(raw: .none, camera: true, now: c0 + 4) == .meeting
              && tm.update(raw: .none, camera: true, now: c0 + 600) == .meeting)
        check("talk: camera off too, it ends", tm.update(raw: .none, camera: false, now: c0 + 601) == .meeting
              && tm.update(raw: .none, camera: false, now: c0 + 608) == .none)
        var blip = TalkTracker()
        _ = blip.update(raw: .meeting, camera: false, now: c0); _ = blip.update(raw: .none, camera: false, now: c0 + 1)
        check("talk: a one-second blip shows nothing", blip.update(raw: .none, camera: false, now: c0 + 5) == .none
              && blip.update(raw: .meeting, camera: false, now: c0 + 6) == .none)
        // Home grows by the character's column: the view (112 pt) and its gap (8 pt), within the window.
        check("the character's column fits the window", BoroMetrics.characterColumn == 120
              && 700 + (BoroMetrics.expandedWide.width - BoroMetrics.expanded.width) + BoroMetrics.characterColumn + 2 * GlowEdge.pad <= BoroMetrics.window.width)
        // Shadow clones: hook event sequences as Claude Code sends them.
        var ct = CloneTracker(); let t0 = Date()
        for i in 1...3 { ct.handle(event: "SubagentStart", session: "s1", msg: ["agent_id": "a\(i)", "agent_type": "Explore"], now: t0) }
        check("clones: one per running subagent", ct.count == 3)
        ct.handle(event: "SubagentStart", session: "s1", msg: ["agent_id": "a1"], now: t0)
        check("clones: a resumed subagent is not a new clone", ct.count == 3)
        ct.handle(event: "SubagentStart", session: "s2", msg: ["agent_id": "a1"], now: t0)
        check("clones: same agent id in another session counts", ct.count == 4)
        ct.handle(event: "SubagentStop", session: "s1", msg: ["agent_id": "zz", "agent_type": ""], now: t0)
        check("clones: stop of an unknown (internal) agent ignored", ct.count == 4)
        ct.handle(event: "SubagentStop", session: "s1", msg: ["agent_id": "a2"], now: t0)
        check("clones: SubagentStop clears its clone", ct.count == 3 && ct.agents["s1/a2"] == nil)
        ct.handle(event: "PostToolUse", session: "s1", msg: ["agent_id": "a3", "tool_name": "Bash"], now: t0.addingTimeInterval(1000))
        ct.expire(now: t0.addingTimeInterval(CloneTracker.quietExpiry + 1))
        check("clones: quiet agents expire, active ones stay", ct.count == 1 && ct.agents["s1/a3"] != nil)
        ct = CloneTracker()
        for i in 1...3 { ct.handle(event: "SubagentStart", session: "s1", msg: ["agent_id": "b\(i)"], now: t0.addingTimeInterval(Double(i))) }
        ct.handle(event: "Stop", session: "s1", msg: ["background_tasks": [["type": "subagent", "status": "running"], ["type": "shell", "status": "running"]]], now: t0)
        check("clones: Stop keeps background subagents still running", ct.count == 1 && ct.agents["s1/b3"] != nil)
        ct.handle(event: "Stop", session: "s1", msg: ["background_tasks": []], now: t0)
        check("clones: main Stop clears the rest", ct.count == 0)
        ct.handle(event: "SubagentStart", session: "s1", msg: ["agent_id": "c1"], now: t0)
        ct.handle(event: "Stop", session: "s1", msg: ["agent_id": "c1"], now: t0)
        check("clones: a Stop with agent_id clears only that clone", ct.count == 0)
        ct.handle(event: "SubagentStart", session: "s1", msg: ["agent_id": "d1"], now: t0)
        ct.handle(event: "SubagentStart", session: "s2", msg: ["agent_id": "d2"], now: t0)
        ct.handle(event: "SessionEnd", session: "s1", msg: [:], now: t0)
        check("clones: SessionEnd clears only that session", ct.count == 1 && ct.agents["s2/d2"] != nil)
        ct.handle(event: "Notification", session: "s2", msg: ["notification_type": "idle_prompt"], now: t0)
        check("clones: idle prompt clears the session", ct.count == 0)
        // Per-clone labels and phases.
        ct = CloneTracker()
        ct.handle(event: "SubagentStart", session: "s1", msg: ["agent_id": "e1", "agent_type": "Explore"], now: t0)
        ct.handle(event: "SubagentStart", session: "s1", msg: ["agent_id": "e2", "agent_type": "my-plugin:code-reviewer"], now: t0)
        ct.handle(event: "SubagentStart", session: "s1", msg: ["agent_id": "e3", "agent_type": "general-purpose"], now: t0)
        var cl = ct.clones(asking: ["s1/e2"])
        check("clones: labelled from agent_type, oldest first", cl.map(\.label) == ["Explore", "Code reviewer", "Helper"])
        check("clones: the agent with a pending permission waves", cl.map(\.phase) == [.working, .needsYou, .working])
        check("clones: no type -> Helper, long types shortened", CloneTracker.label("") == "Helper" && CloneTracker.label("a-very-long-agent-name").count <= 14)
        ct.handle(event: "SubagentStop", session: "s1", msg: ["agent_id": "e1", "agent_type": "Explore"], now: t0)
        cl = ct.clones(asking: [])
        check("clones: a finished clone shows done before it goes", ct.count == 2 && cl.first?.phase == .done && cl.first?.label == "Explore")
        ct.expire(now: t0.addingTimeInterval(CloneTracker.doneHold + 0.1))
        check("clones: then it leaves", ct.clones(asking: []).count == 2)
        ct.handle(event: "SubagentStop", session: "s1", msg: ["agent_id": "e2"], now: t0)
        ct.handle(event: "SubagentStart", session: "s1", msg: ["agent_id": "e2"], now: t0)
        cl = ct.clones(asking: [])
        check("clones: resumed while done keeps its place and type", cl.map(\.label) == ["Code reviewer", "Helper"] && cl.allSatisfy { $0.phase == .working })
        ct.handle(event: "Stop", session: "s1", msg: ["background_tasks": []], now: t0)
        check("clones: main Stop sends the rest off as done", ct.count == 0 && ct.clones(asking: []).allSatisfy { $0.phase == .done })
        ct.handle(event: "SessionEnd", session: "s1", msg: [:], now: t0)
        check("clones: SessionEnd clears done clones too", ct.clones(asking: []).isEmpty)
        // Manifest parsing: path escapes and missing files are refused, idle is required.
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("boro-pack-test-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tmp.appendingPathComponent("art"), withIntermediateDirectories: true)
        let png = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 4, pixelsHigh: 4, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                   isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)?.representation(using: .png, properties: [:])
        try? png?.write(to: tmp.appendingPathComponent("art/a.png"))
        let good = #"{"name":"T","states":{"idle":{"still":"art/a.png","height":100},"music":{"still":"../../etc/passwd"},"sleeping":{"still":"art/missing.png"}}}"#
        let p = CharacterManifest.parse(Data(good.utf8), folder: tmp)
        check("manifest loads", p != nil)
        check("idle art kept", p?.media["idle"]?.still != nil)
        check("path outside the pack refused", p?.media["music"] == nil)
        check("missing file refused", p?.media["sleeping"] == nil)
        check("meeting falls back to idle art", p?.media(for: .meeting, alt: false)?.still == p?.media["idle"]?.still)
        check("a call and a meeting fall back to idle art", p?.media(for: .call, alt: false)?.still == p?.media["idle"]?.still
              && p?.media(for: .inMeeting, alt: false)?.still == p?.media["idle"]?.still)
        check("clone effect defaults to smoke", p?.cloneEffect == .smoke)
        let fx = #"{"states":{"idle":{"still":"art/a.png"}},"clones":{"effect":"foxfire"}}"#
        check("clone effect from the manifest", CharacterManifest.parse(Data(fx.utf8), folder: tmp)?.cloneEffect == .foxfire)
        let bad = #"{"states":{"idle":{"still":"art/a.png"}},"clones":{"effect":"lasers"}}"#
        check("unknown clone effect -> smoke", CharacterManifest.parse(Data(bad.utf8), folder: tmp)?.cloneEffect == .smoke)
        check("no idle -> no pack", CharacterManifest.parse(Data(#"{"states":{"music":{"still":"art/a.png"}}}"#.utf8), folder: tmp) == nil)
        check("face defaults to the upper middle of the still", p?.face == CharacterPack.defaultFace)
        let dm = #"{"states":{"idle":{"still":"art/a.png"}},"desktop":{"gait":"trot","walkA":"art/a.png","drag":"../x.png","nonsense":"art/a.png"}}"#
        let dp = CharacterManifest.parse(Data(dm.utf8), folder: tmp)
        check("desktop poses from the manifest: known names only, inside the pack", dp?.desk.keys.sorted() == ["walkA"] && dp?.gait == .trot)
        check("a pack without desktop art still walks", p?.desk.isEmpty == true && p?.gait == .walk)
        let face = #"{"states":{"idle":{"still":"art/a.png"}},"face":[0.1,0.2,0.5,0.6]}"#
        check("face from the manifest", CharacterManifest.parse(Data(face.utf8), folder: tmp)?.face == CGRect(x: 0.1, y: 0.2, width: 0.5, height: 0.6))
        let outside = #"{"states":{"idle":{"still":"art/a.png"}},"face":[0.6,0.2,0.6,0.6]}"#
        check("a face that leaves the still -> the default", CharacterManifest.parse(Data(outside.utf8), folder: tmp)?.face == CharacterPack.defaultFace)
        check("a face that is not four numbers -> the default", CharacterManifest.parse(Data(#"{"states":{"idle":{"still":"art/a.png"}},"face":"top"}"#.utf8), folder: tmp)?.face == CharacterPack.defaultFace)
        try? FileManager.default.removeItem(at: tmp)
        // On from the first run; a saved "off" is respected.
        check("the character is on until it is switched off", CharacterPrefs().enabled)
        let savedOff = try? JSONDecoder().decode(CharacterPrefs.self, from: Data(#"{"enabled":false,"packID":"builtin:dot"}"#.utf8))
        check("a saved 'off' stays off", savedOff?.enabled == false && savedOff?.packID == "builtin:dot")
        check("settings saved without the switch get it on", (try? JSONDecoder().decode(CharacterPrefs.self, from: Data("{}".utf8)))?.enabled == true)
        // A saved built-in that no longer ships becomes the default; everything else is left alone.
        let ids = ["builtin:wisp", "builtin:dot", "builtin:bloom", "pack:mine"]
        check("default character is Wisp", CharacterLibrary.defaultID == "builtin:wisp")
        check("a built-in that is gone -> the default", CharacterLibrary.replacement(for: "builtin:gone", available: ids) == "builtin:wisp")
        check("a built-in that is still here is kept", CharacterLibrary.replacement(for: "builtin:bloom", available: ids) == nil)
        check("a personal pack is kept, even when its folder is missing", CharacterLibrary.replacement(for: "pack:other", available: ids) == nil)
        check("no default installed -> nothing is changed", CharacterLibrary.replacement(for: "builtin:gone", available: ["pack:mine"]) == nil)
        // The settings at launch: a new install, and saved settings that name a built-in that is gone.
        let fresh = CharacterLibrary.startingPrefs(CharacterPrefs(), available: ["builtin:wisp", "builtin:dot", "builtin:bloom"])
        check("a new install starts as the default, on", fresh?.packID == "builtin:wisp" && fresh?.enabled == true)
        check("a new install with a personal pack starts as that pack", CharacterLibrary.startingPrefs(CharacterPrefs(), available: ids)?.packID == "pack:mine")
        var old = CharacterPrefs()
        old.packID = "builtin:gone"
        let movedOn = CharacterLibrary.startingPrefs(old, available: ids)
        check("a saved built-in that is gone moves to the default and stays on", movedOn?.packID == "builtin:wisp" && movedOn?.enabled == true)
        old.enabled = false
        old.reduceMotion = true
        let movedOff = CharacterLibrary.startingPrefs(old, available: ids)
        check("... and a character that was off stays off", movedOff?.packID == "builtin:wisp" && movedOff?.enabled == false)
        check("... with its other settings as they were", movedOff?.reduceMotion == true && movedOff?.touchBar == old.touchBar && movedOff?.clones == old.clones)
        old.packID = "builtin:dot"
        check("saved settings that name a built-in that is still here are left alone", CharacterLibrary.startingPrefs(old, available: ids) == nil)
        // Out on the desktop (DeskCharacter.swift).
        check("desk: out when the setting is on and it can move", DeskRules.out(on: true, hasPack: true, stills: false, state: .idle)
              && DeskRules.out(on: true, hasPack: true, stills: false, state: .approval) && DeskRules.out(on: true, hasPack: true, stills: false, state: .call))
        check("desk: in the notch when the setting is off, without a character, or as stills", !DeskRules.out(on: false, hasPack: true, stills: false, state: .idle)
              && !DeskRules.out(on: true, hasPack: false, stills: false, state: .idle) && !DeskRules.out(on: true, hasPack: true, stills: true, state: .idle))
        check("desk: in the notch for a full-screen video and in a meeting", !DeskRules.out(on: true, hasPack: true, stills: false, state: .movie)
              && !DeskRules.out(on: true, hasPack: true, stills: false, state: .inMeeting))
        check("desk: the eyes follow a pointer to the side", DeskRules.look(dx: -300, dy: 40) == .lookLeft && DeskRules.look(dx: 240, dy: -60) == .lookRight)
        check("desk: ... and look ahead when it is close by or right above", DeskRules.look(dx: 30, dy: 0) == nil && DeskRules.look(dx: 100, dy: 600) == nil)
        var fl = DeskFlight(p: CGPoint(x: 500, y: 400), v: .zero)
        var steps = 0, rest = false
        while !rest && steps < 2000 { rest = fl.step(1.0 / 60, ground: 80, left: 40, right: 1400, top: 900); steps += 1 }
        check("desk: let go in the air, it falls and comes to rest on the ground", rest && fl.p.y == 80 && fl.p.x == 500 && fl.v == .zero && steps > 10 && steps < 400)
        fl = DeskFlight(p: CGPoint(x: 1300, y: 300), v: CGVector(dx: 2000, dy: 900))
        steps = 0; rest = false
        var maxX: CGFloat = 0, minY: CGFloat = 1e9, bounced = false
        while !rest && steps < 3000 { rest = fl.step(1.0 / 60, ground: 80, left: 40, right: 1400, top: 900); steps += 1; maxX = max(maxX, fl.p.x); minY = min(minY, fl.p.y); if fl.v.dx < 0 { bounced = true } }
        check("desk: thrown at a side of the screen, it bounces back and never leaves it", rest && bounced && maxX <= 1400 && minY >= 80)
        fl = DeskFlight(p: CGPoint(x: 700, y: 600), v: CGVector(dx: 300, dy: 2600))
        steps = 0; rest = false
        var maxY: CGFloat = 0, cameDown = false, xs: [CGFloat] = []
        while !rest && steps < 3000 { rest = fl.step(1.0 / 60, ground: 80, left: 40, right: 1400, top: 900); steps += 1; maxY = max(maxY, fl.p.y); xs.append(fl.p.x); if fl.p.y == 900 { cameDown = fl.v.dy < 0 } }
        check("desk: thrown at the top, it bounces down like off a side and never leaves the screen", rest && maxY == 900 && cameDown && fl.p.y == 80)
        check("desk: ... and keeps going the way it was thrown", zip(xs, xs.dropFirst()).allSatisfy { $1 >= $0 } && fl.p.x > 700)
        let at = 10.0
        check("desk: a drag that was still when let go is put down", DeskRules.release([(at, CGPoint(x: 5, y: 5)), (at + 0.05, CGPoint(x: 5, y: 5)), (at + 0.1, CGPoint(x: 5, y: 5))]) == .zero)
        let thrown = DeskRules.release([(at, CGPoint(x: 0, y: 0)), (at + 0.2, CGPoint(x: 0, y: 0)), (at + 0.25, CGPoint(x: 60, y: 30)), (at + 0.3, CGPoint(x: 120, y: 60))])
        check("desk: a flick is a throw, at the speed of its last moment", abs(thrown.dx - 1200) < 1 && abs(thrown.dy - 600) < 1 && hypot(thrown.dx, thrown.dy) > DeskRules.throwSpeed)
        check("desk: a throw is never faster than the limit", abs(DeskRules.release([(at, .zero), (at + 0.05, CGPoint(x: 9000, y: -9000))]).dx) <= 2600)
        // Thrown, it goes on its thread (DeskWeb).
        check("desk: a throw goes on its thread, unless it was put down or thrown down at the ground",
              DeskRules.onThread(CGVector(dx: 1200, dy: 100)) && DeskRules.onThread(CGVector(dx: -60, dy: 1800)) && DeskRules.onThread(CGVector(dx: 900, dy: -700))
              && !DeskRules.onThread(CGVector(dx: 100, dy: 60)) && !DeskRules.onThread(CGVector(dx: 200, dy: -1500)))
        let webRoom = DeskWeb.Room(ground: 80, left: 50, right: 1678, top: 1117, body: 100)
        /// A throw from a head at (x, y) with the speed (vx, vy), followed to the ground.
        func thrownOnThread(_ x: CGFloat, _ y: CGFloat, _ vx: CGFloat, _ vy: CGFloat)
            -> (landed: Bool, seconds: Double, threads: Int, far: CGFloat, inside: Bool, steep: CGFloat, end: CGPoint, lean: CGFloat) {
            var w = DeskWeb(head: CGPoint(x: x, y: y), v: CGVector(dx: vx, dy: vy), room: webRoom)
            let way: CGFloat = vx < 0 ? -1 : 1
            var n = 0, landed = false, inside = true, far: CGFloat = 0, steep: CGFloat = 0
            while !landed && n < 900 {
                landed = w.step(1.0 / 60, room: webRoom) == .landed
                n += 1
                let f = w.feet(webRoom)
                far = max(far, (w.p.x - x) * way)
                if w.taut, !w.lowering, w.age > 0.25 { steep = max(steep, abs(w.angle)) }
                if w.p.y > webRoom.top || f.y < webRoom.ground - 1 || min(w.p.x, f.x) < webRoom.left - 1 || max(w.p.x, f.x) > webRoom.right + 1 { inside = false }
            }
            return (landed, Double(n) / 60, w.threads, far, inside, steep, w.feet(webRoom), w.lean)
        }
        let soft = thrownOnThread(500, 600, 420, 0), mid = thrownOnThread(500, 600, 1200, 100), hard = thrownOnThread(500, 600, 2400, 300)
        check("desk: thrown to a side, it swings that way on its thread and comes down on it", mid.landed && mid.far > 600 && mid.end.x > 700 && abs(mid.end.y - 80) < 1.5 && abs(mid.lean) < 0.15)
        check("desk: ... further the harder it was thrown, and never steeper than it may", soft.far > 150 && soft.far < mid.far && mid.far < hard.far && hard.steep <= DeskWeb.steep + 0.05 && mid.steep > soft.steep)
        check("desk: ... a soft throw is one swing; a wide one is followed by one back, on a new thread", soft.threads < mid.threads && mid.threads <= DeskWeb.most + 1 && mid.end.x < 500 + mid.far - 100)
        let wall = thrownOnThread(1450, 600, 2000, 400)
        check("desk: thrown at a side of the screen, it kicks off on a new thread the other way", wall.landed && wall.inside && wall.threads >= 2 && wall.end.x < 1300)
        let mirror = thrownOnThread(864, 600, -1200, 100), right = thrownOnThread(864, 600, 1200, 100)
        check("desk: ... the same to the left as to the right", abs((mirror.end.x - 864) + (right.end.x - 864)) < 1 && mirror.threads == right.threads)
        var allIn = true, allDown = true, longest = 0.0
        for x in stride(from: CGFloat(60), through: 1670, by: 230) {
            for y in [CGFloat(180), 420, 760, 1100] {
                for (vx, vy) in [(2600, 2600), (-2600, 900), (1500, 0), (-400, 40), (30, 2200), (-900, 1400), (700, -600), (-2600, -2000)] as [(CGFloat, CGFloat)] {
                    let t = thrownOnThread(x, y, vx, vy)
                    allIn = allIn && t.inside && t.threads <= DeskWeb.most + 1
                    allDown = allDown && t.landed && abs(t.end.y - 80) < 1.5 && abs(t.lean) < 0.3
                    longest = max(longest, t.seconds)
                }
            }
        }
        check("desk: a pose a pack has no art for shows the next best one", DeskPose.swingB.fallback == .swing && DeskPose.swing.fallback == .drag
              && DeskPose.reach.fallback == .drag && DeskPose.lower.fallback == .drag && DeskPose.drag.fallback == nil && DeskPose.walkA.fallback == nil)
        check("desk: wherever and however it is thrown, it never leaves the screen", allIn)
        check("desk: ... and comes down to the ground, hanging nearly straight, before long", allDown && longest < 6.5)
        let sw = stride(from: 0.0, through: 1.0, by: 0.01).map { DeskRules.swing($0) }
        check("desk: down from the notch, the thread only lets out, from nothing to all of it", sw.first?.out == 0 && sw.last?.out == 1 && zip(sw, sw.dropFirst()).allSatisfy { $1.out >= $0.out })
        check("desk: ... it hangs straight as it leaves the notch and as it reaches the ground", abs(sw[0].angle) < 1e-9 && abs(sw[100].angle) < 1e-9)
        let widest = sw.map { abs($0.angle) }.max() ?? 0, turns = zip(sw, sw.dropFirst()).filter { $0.angle * $1.angle < 0 }.count
        check("desk: ... and swings to both sides on the way, widest early, never wildly", widest > 0.35 && widest < 0.6 && turns >= 3
              && sw.contains { $0.angle > 0.2 } && sw.contains { $0.angle < -0.2 } && (sw.firstIndex { abs($0.angle) == widest } ?? 100) < 50)
        let up = stride(from: 0.0, through: 1.0, by: 0.01).map { DeskRules.swingUp($0, from: 0.9) }
        check("desk: back up, it starts where it stands, with all its thread out", up[0].out == 1 && abs(up[0].angle - 0.9) < 1e-9)
        check("desk: ... the thread is only pulled in, and it arrives hanging straight", up[100].out == 0 && abs(up[100].angle) < 1e-9 && zip(up, up.dropFirst()).allSatisfy { $1.out <= $0.out })
        check("desk: ... swinging through under the notch and back, never wider than it started",
              up.allSatisfy { abs($0.angle) <= 0.9 + 1e-9 } && zip(up, up.dropFirst()).filter { $0.angle * $1.angle < 0 }.count >= 2 && up.contains { $0.angle < -0.1 })
        check("desk: ... the same from the other side", abs(DeskRules.swingUp(0.3, from: -0.9).angle + DeskRules.swingUp(0.3, from: 0.9).angle) < 1e-9)
        let dip = stride(from: 0.0, through: 1.0, by: 0.05).map { DeskRules.swingDip($0, from: 0.3, side: -1) }
        check("desk: let go on the notch, it dips from where it hangs out to the side", dip[0].out == 0 && abs(dip[0].angle - 0.3) < 1e-9 && dip[20].out == 1 && abs(dip[20].angle + 0.5) < 1e-9
              && zip(dip, dip.dropFirst()).allSatisfy { $1.out >= $0.out && $1.angle <= $0.angle + 1e-9 })
        check("desk: ... to either side", abs(DeskRules.swingDip(1, from: 0, side: 1).angle - 0.5) < 1e-9)
        let notch = CGSize(width: 200, height: 32)
        check("desk: let go on the notch, it goes back in", DeskRules.onNotch(CGPoint(x: 760, y: 970), top: 982, midX: 756, notch: notch)
              && DeskRules.onNotch(CGPoint(x: 880, y: 930), top: 982, midX: 756, notch: notch))
        check("desk: ... and nowhere else: not beside it, not below it, not in a top corner", !DeskRules.onNotch(CGPoint(x: 1000, y: 975), top: 982, midX: 756, notch: notch)
              && !DeskRules.onNotch(CGPoint(x: 756, y: 880), top: 982, midX: 756, notch: notch) && !DeskRules.onNotch(CGPoint(x: 20, y: 980), top: 982, midX: 756, notch: notch))
        var away = CharacterPrefs()
        away.desktop = false
        let kept = (try? JSONEncoder().encode(away)).flatMap { try? JSONDecoder().decode(CharacterPrefs.self, from: $0) }
        check("desk: the setting is saved, and on for settings from before it existed", kept?.desktop == false
              && (try? JSONDecoder().decode(CharacterPrefs.self, from: Data(#"{"enabled":true,"packID":"builtin:dot"}"#.utf8)))?.desktop == true)
        away.thrown = .bounce
        let flung = (try? JSONEncoder().encode(away)).flatMap { try? JSONDecoder().decode(CharacterPrefs.self, from: $0) }
        check("desk: what a throw does is saved; it swings on its thread for settings from before that, or with a word it does not know", flung?.thrown == .bounce
              && CharacterPrefs().thrown == .thread
              && (try? JSONDecoder().decode(CharacterPrefs.self, from: Data(#"{"enabled":true,"desktop":true}"#.utf8)))?.thrown == .thread
              && (try? JSONDecoder().decode(CharacterPrefs.self, from: Data(#"{"enabled":true,"thrown":"orbit"}"#.utf8)))?.thrown == .thread)
        // Keeping clear of where you type (DeskTyping.swift). The character is 80 wide here, on ground at 1, 100 tall.
        let field: ClosedRange<CGFloat> = 60...1650
        check("typing: a text cursor down where it stands is kept clear, with room for words on both sides",
              DeskRules.typingZone(CGRect(x: 800, y: 70, width: 0, height: 16), exact: true, ground: 1, height: 100) == (800 - DeskRules.typingRoom)...(800 + DeskRules.typingRoom))
        check("typing: ... one higher up the screen is nothing to it", DeskRules.typingZone(CGRect(x: 800, y: 400, width: 0, height: 16), exact: true, ground: 1, height: 100) == nil
              && DeskRules.typingZone(CGRect(x: 800, y: 116, width: 0, height: 16), exact: true, ground: 1, height: 100) == nil)
        check("typing: a text field without a known cursor is kept clear whole", DeskRules.typingZone(CGRect(x: 500, y: 20, width: 400, height: 30), exact: false, ground: 1, height: 100) == 484.0...916.0)
        let zone: ClosedRange<CGFloat> = 640...960
        check("typing: standing in it, it goes out on the side it is nearer to", DeskRules.stepAside(x: 700, half: 40, zone: zone, walls: field) == 600
              && DeskRules.stepAside(x: 900, half: 40, zone: zone, walls: field) == 1000)
        check("typing: ... its whole width clear of it, and it stays where it is clear already", DeskRules.stepAside(x: 610, half: 40, zone: zone, walls: field) == 600
              && DeskRules.stepAside(x: 600, half: 40, zone: zone, walls: field) == nil && DeskRules.stepAside(x: 1200, half: 40, zone: zone, walls: field) == nil)
        check("typing: at a side of the screen with no room, it goes out the other way", DeskRules.stepAside(x: 100, half: 40, zone: 20.0...340.0, walls: field) == 380
              && DeskRules.stepAside(x: 1600, half: 40, zone: 1400.0...1700.0, walls: field) == 1360)
        check("typing: with room on neither side it stays", DeskRules.stepAside(x: 800, half: 40, zone: 0.0...1710.0, walls: field) == nil)
        check("typing: it walks only on its own side of it", DeskRules.ownSide(x: 300, half: 40, zone: zone, walls: field) == 60.0...600.0
              && DeskRules.ownSide(x: 1300, half: 40, zone: zone, walls: field) == 1000.0...1650.0)
        check("typing: ... anywhere to get out of it, and never outside the walls", DeskRules.ownSide(x: 800, half: 40, zone: zone, walls: field) == field
              && DeskRules.ownSide(x: 60, half: 40, zone: 0.0...2000.0, walls: field) == field && DeskRules.ownSide(x: 70, half: 40, zone: 150.0...2000.0, walls: field) == 60.0...110.0)
        var typed = CharacterPrefs()
        typed.clearOfTyping = false
        check("typing: the setting is saved, and on for settings from before it existed",
              (try? JSONEncoder().encode(typed)).flatMap { try? JSONDecoder().decode(CharacterPrefs.self, from: $0) }?.clearOfTyping == false
              && (try? JSONDecoder().decode(CharacterPrefs.self, from: Data(#"{"enabled":true,"desktop":true}"#.utf8)))?.clearOfTyping == true)
        let apps = FileManager.default.temporaryDirectory.appendingPathComponent("boro-typing-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
        for path in ["Editor/Electron Framework.framework", "Browser/Some Browser Framework.framework/Helpers", "Native/Sparkle.framework", "Plain/Own Framework.framework/Resources"] {
            try? FileManager.default.createDirectory(at: apps.appendingPathComponent(path), withIntermediateDirectories: true)
        }
        check("typing: apps built on a browser engine are known by the framework inside them, and are never asked",
              DeskTyping.isWebBuilt(frameworks: apps.appendingPathComponent("Editor")) && DeskTyping.isWebBuilt(frameworks: apps.appendingPathComponent("Browser")))
        check("typing: ... other apps are asked", !DeskTyping.isWebBuilt(frameworks: apps.appendingPathComponent("Native")) && !DeskTyping.isWebBuilt(frameworks: apps.appendingPathComponent("Plain"))
              && !DeskTyping.isWebBuilt(frameworks: apps.appendingPathComponent("Missing")))
        try? FileManager.default.removeItem(at: apps)
        // The built-in packs, as bundled in the app (a bare binary has no Resources beside it).
        let library = CharacterLibrary.shared
        if let res = Bundle.main.resourceURL?.appendingPathComponent("Characters", isDirectory: true), FileManager.default.fileExists(atPath: res.path) {
            check("built-in characters: Wisp, Dot, Bloom, Tot, Pip, Kit", library.packs.filter(\.isBuiltIn).map(\.name) == ["Wisp", "Dot", "Bloom", "Tot", "Pip", "Kit"])
            check("how each gets along on the desktop", library.packs.filter(\.isBuiltIn).map(\.gait) == [.float, .walk, .tumble, .walk, .trot, .trot])
            check("the default character is installed", library.pack(CharacterLibrary.defaultID) != nil && library.fallback?.id == CharacterLibrary.defaultID)
            check("built-in clone effects", library.pack("builtin:wisp")?.cloneEffect == .foxfire && library.pack("builtin:dot")?.cloneEffect == .foxfire
                  && library.pack("builtin:bloom")?.cloneEffect == .foxfire && library.pack("builtin:tot")?.cloneEffect == .flour && library.pack("builtin:kit")?.cloneEffect == .smoke)
            for pk in library.packs where pk.isBuiltIn {
                let own = ["idle", "idleAlt", "sleeping", "music", "movie", "thinking", "approval", "finished", "shelf", "call", "inMeeting"]
                check("\(pk.name): its own art for every state, and it loads", own.allSatisfy { k in pk.media[k]?.still.flatMap { pk.image($0) } != nil })
                check("\(pk.name): Touch Bar stills load", ["idle", "thinking", "approval", "finished", "sleeping"].allSatisfy { k in pk.compact[k].flatMap { pk.image($0) } != nil })
                check("\(pk.name): the idle art can be measured", CharacterRigView.artRect(pk).map { $0.width > 20 && $0.height > 20 } == true)
                check("\(pk.name): the whole Touch Bar still is its face", pk.face == CGRect(x: 0, y: 0, width: 1, height: 1))
                // Out on the desktop: the poses every built-in has, and each is drawn as large as the idle still.
                let desk: [DeskPose] = [.walkA, .walkB, .drag, .perk, .boop, .lookLeft, .lookRight, .fall, .land, .slump, .hello]
                let idleSize = pk.media["idle"]?.still.flatMap { pk.image($0) }.map { [$0.width, $0.height] }
                check("\(pk.name): its poses for the desktop load, as large as the idle still",
                      desk.allSatisfy { p in pk.desk[p.rawValue].flatMap { pk.image($0) }.map { [$0.width, $0.height] } == idleSize })
                // On its thread: an arm out for it, swinging on it, letting itself down, each with the place its thread ends.
                let onThread: [DeskPose] = [.reach, .swing, .lower]
                check("\(pk.name): its poses on a thread load, each with where the thread ends on it",
                      onThread.allSatisfy { p in pk.desk[p.rawValue].flatMap { pk.image($0) } != nil && pk.grips[p.rawValue] != nil
                          && CharacterRigView.deskFrame(pk, pose: p.rawValue).map { $0.width >= 100 && $0.height >= 100 } == true })
                if let idle = CharacterRigView.artRect(pk) {
                    // The hand is on the figure, not far out of the box the figure stands in.
                    let hands = onThread.compactMap { p -> CGPoint? in
                        guard let g = pk.grips[p.rawValue], let f = CharacterRigView.deskFrame(pk, pose: p.rawValue) else { return nil }
                        return CGPoint(x: f.minX + g.x * f.width, y: f.minY + g.y * f.height)
                    }
                    check("\(pk.name): ... a place near the figure", hands.count == 3 && hands.allSatisfy { idle.insetBy(dx: -34, dy: -34).contains($0) })
                }
                // On Home the idle pose fills the character's column, so a pose that sticks out of the
                // idle outline is cut off by the boro's edge or lands on the cards (7 pt leeway).
                if let idle = CharacterRigView.artRect(pk) {
                    let poses: [(CharacterState, Bool)] = CharacterState.allCases.filter { $0 != .movie }.map { ($0, false) } + [(.idle, true)]
                    let out = poses.filter { st, alt in
                        guard let r = CharacterRigView.artRect(pk, state: st, alt: alt) else { return false }
                        return r.minX < idle.minX - 7 || r.maxX > idle.maxX + 7 || r.minY < idle.minY - 7
                    }
                    check("\(pk.name): every pose stays inside the idle outline" + (out.isEmpty ? "" : " (not: " + out.map { $0.0.rawValue }.joined(separator: ", ") + ")"), out.isEmpty)
                }
            }
        } else {
            lines.append("SKIP built-in characters (no Characters folder beside this binary)")
        }
        // Installed packs.
        for pk in CharacterLibrary.shared.packs {
            let states = CharacterState.allCases.filter { pk.media(for: $0, alt: false) != nil }.map(\.rawValue)
            let videos = pk.media.values.compactMap(\.video).count
            lines.append("pack \(pk.id) '\(pk.name)': \(states.count) states with art, \(videos) videos, \(pk.compact.count) Touch Bar stills")
        }
        if let out = ProcessInfo.processInfo.environment["BORO_SELFTEST_OUT"] {
            func save(_ img: CGImage?, _ pk: CharacterPack, _ name: String) {
                guard let img else { return }
                let url = URL(fileURLWithPath: out).appendingPathComponent("\(pk.id.replacingOccurrences(of: ":", with: "-"))-\(name).png")
                try? NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?.write(to: url)
            }
            // The open boro's dark blue, so the art is judged on the colour it really sits on.
            let boro = NSColor(red: 0.075, green: 0.095, blue: 0.13, alpha: 1)
            let clones = [CharacterClone(key: "t/1", label: "Explore", phase: .working, ordinal: 1),
                          CharacterClone(key: "t/2", label: "Plan", phase: .needsYou, ordinal: 2),
                          CharacterClone(key: "t/3", label: "Code reviewer", phase: .done, ordinal: 3)]
            for pk in CharacterLibrary.shared.packs {
                for st in CharacterState.allCases {
                    save(CharacterRigView.snapshot(st, pack: pk), pk, st.rawValue)
                    // As small as it gets: the closed pill, and the Touch Bar slot with its own stills.
                    save(CharacterRigView.snapshot(st, pack: pk, size: CGSize(width: 31, height: 30), backdrop: .black, scale: 4), pk, "pill-" + st.rawValue)
                    save(CharacterRigView.snapshot(st, pack: pk, size: CGSize(width: 44, height: 30), compact: true, backdrop: .black, scale: 4), pk, "touchbar-" + st.rawValue)
                }
                save(CharacterRigView.snapshot(.idle, pack: pk, alt: true), pk, "idleAlt")
                // Home's column (the idle art scaled to fill it) and the approval card's column.
                save(CharacterRigView.snapshot(.idle, pack: pk, size: CGSize(width: 112, height: 132), fitArt: true, backdrop: boro), pk, "home-idle")
                save(CharacterRigView.snapshot(.thinking, pack: pk, size: CGSize(width: 112, height: 132), fitArt: true, backdrop: boro), pk, "home-thinking")
                save(CharacterRigView.snapshot(.approval, pack: pk, size: CGSize(width: 150, height: 158), backdrop: boro), pk, "card-approval")
                // Shadow clones beside it, and their faces in the closed pill.
                save(CharacterRigView.snapshot(.thinking, pack: pk, clones: clones, backdrop: boro), pk, "clones")
                save(CloneHeadsView.snapshot(clones, pack: pk), pk, "clone-heads")
            }
        }
        lines.append(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
        print(lines.joined(separator: "\n"))
        fflush(stdout)
        exit(failures == 0 ? 0 : 1)
    }
}
