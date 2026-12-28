import AppKit
import CoreAudio
import Darwin

// MARK: - On a call, in a meeting
//
// The character picks up a phone while a call is on and puts a headset on in a meeting. Boro
// tells the two apart by the app that has the microphone on: macOS lists the processes that
// are recording (CoreAudio process objects, macOS 14.2+), with their bundle id. Nothing is
// listened to and nothing is recorded; no permission is needed.
//
// Event driven: listeners on that list. While a call or meeting shows, the list is read again
// every 3 seconds, so a missed "off" never leaves the phone at its ear.

enum TalkKind: String { case none, call, meeting }

/// Which recording apps mean a phone call and which a meeting. Pure, so it is checked headless.
enum TalkRules {
    /// Phone-style calls. FaceTime and the iPhone's calls play through two system helpers
    /// (avconferenced, callservicesd), so those count too.
    static let callApps = ["com.apple.FaceTime", "com.apple.mobilephone", "com.apple.avconferenced", "com.apple.TelephonyUtilities",
                           "net.whatsapp.WhatsApp", "desktop.WhatsApp", "ru.keepcoder.Telegram", "org.telegram.desktop",
                           "org.whispersystems.signal-desktop", "com.facebook.archon", "com.viber.osx", "com.skype.skype",
                           "jp.naver.line.mac", "com.tencent.xinWeChat"]
    /// Meeting apps, and apps that take notes of a meeting while it runs.
    static let meetingApps = ["us.zoom", "com.microsoft.teams", "com.microsoft.teams2", "Cisco-Systems.Spark", "com.cisco.webexmeetingsapp",
                              "com.webex.meetingmanager", "com.tinyspeck.slackmacgap", "com.hnc.Discord", "com.ringcentral.glip",
                              "org.jitsi.jitsi-meet", "app.tuple.app", "com.granola.app"]
    /// Browsers: Google Meet, Cal.com, Zoom and Teams on the web, and every other meeting that
    /// runs on a page. Safari records through WebKit's own helper.
    static let browsers = ["com.apple.Safari", "com.apple.SafariTechnologyPreview", "com.apple.WebKit", "com.google.Chrome",
                           "org.chromium.Chromium", "company.thebrowser.Browser", "company.thebrowser.dia", "org.mozilla.firefox",
                           "org.mozilla.firefoxdeveloperedition", "org.mozilla.nightly", "org.mozilla.plugincontainer",
                           "com.microsoft.edgemac", "com.brave.Browser", "com.operasoftware.Opera", "com.vivaldi.Vivaldi",
                           "app.zen-browser.zen"]
    /// System helpers that carry a call but have no bundle id on some systems: matched by file name.
    static let callHelpers = ["avconferenced", "callservicesd"]

    /// An app, or one of its helpers (their ids start with the app's).
    static func isOne(of ids: [String], _ bundle: String) -> Bool {
        let b = bundle.lowercased()
        return ids.contains { let id = $0.lowercased(); return b == id || b.hasPrefix(id + ".") }
    }

    /// What one recording process says. `path` is its executable.
    static func kind(bundle: String, path: String) -> TalkKind {
        if isOne(of: callApps, bundle) || callHelpers.contains((path as NSString).lastPathComponent) { return .call }
        if isOne(of: meetingApps, bundle) || isOne(of: browsers, bundle) { return .meeting }
        return .none   // dictation, a recorder, a voice assistant: neither
    }

    /// A call wins over a meeting (a phone call taken while a meeting page is still open).
    static func kind(recording: [(bundle: String, path: String)]) -> TalkKind {
        let kinds = recording.map { kind(bundle: $0.bundle, path: $0.path) }
        return kinds.contains(.call) ? .call : kinds.contains(.meeting) ? .meeting : .none
    }
}

/// Steadies the reading. A look starts once the microphone has been on for a moment (a sound
/// check is not a call) and ends a few seconds after it goes off (a short mute is not the end).
/// With the camera still on, a silent microphone means muted, and the look stays.
struct TalkTracker {
    static let startAfter: TimeInterval = 2
    static let endAfter: TimeInterval = 6
    private(set) var shown: TalkKind = .none
    /// When `shown` began (nil while nothing shows).
    private(set) var since: Date?
    private var pending: TalkKind = .none
    private var pendingSince = Date.distantPast
    private var lostAt: Date?

    mutating func update(raw: TalkKind, camera: Bool, now: Date) -> TalkKind {
        if raw == .none {
            pending = .none
            guard shown != .none else { return .none }
            if camera { lostAt = nil; return shown }
            let lost = lostAt ?? now
            lostAt = lost
            if now.timeIntervalSince(lost) >= Self.endAfter { shown = .none; since = nil; lostAt = nil }
            return shown
        }
        lostAt = nil
        if raw == shown { pending = .none; return shown }
        if pending != raw { pending = raw; pendingSince = now }
        if now.timeIntervalSince(pendingSince) >= Self.startAfter { shown = raw; since = now; pending = .none }
        return shown
    }
}

@MainActor
final class CallWatch {
    static let shared = CallWatch()

    private var tracker = TalkTracker()
    private var raw: TalkKind = .none
    /// The app that is talking, for the Touch Bar line (nil for the system's own call helpers).
    private(set) var app: String?
    /// Debug: a made-up reading instead of the real one (nil: the real one).
    var sim: TalkKind?
    private var started = false
    private var lastRead = Date.distantPast
    private var listBlock: AudioObjectPropertyListenerBlock?
    private var processBlocks: [AudioObjectID: AudioObjectPropertyListenerBlock] = [:]
    private var recheck: Task<Void, Never>?

    /// When the call or meeting that shows now began.
    var since: Date? { tracker.since }

    func start() {
        guard !started else { return }
        started = true
        var list = Self.address(kAudioHardwarePropertyProcessObjectList)
        let b: AudioObjectPropertyListenerBlock = { _, _ in
            MainActor.assumeIsolated { CallWatch.shared.attach(); CallWatch.shared.readSoon() }
        }
        if AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &list, .main, b) == noErr { listBlock = b }
        attach()
        read()
    }

    /// What to show now. Called by the character's one-second tick.
    func current(now: Date = Date()) -> TalkKind {
        if sim == nil, raw != .none || tracker.shown != .none, now.timeIntervalSince(lastRead) >= 3 { read() }
        return tracker.update(raw: sim ?? raw, camera: sim == nil && BoroContext.shared.cameraInUse, now: now)
    }

    // MARK: Reading

    private nonisolated static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }

    /// One listener per process that could record, kept in step with the list.
    private func attach() {
        var running = Self.address(kAudioProcessPropertyIsRunningInput)
        let current = Set(CameraGuard.audioProcesses())
        for (id, b) in processBlocks where !current.contains(id) {
            AudioObjectRemovePropertyListenerBlock(id, &running, .main, b)
            processBlocks[id] = nil
        }
        for id in current where processBlocks[id] == nil {
            let b: AudioObjectPropertyListenerBlock = { _, _ in MainActor.assumeIsolated { CallWatch.shared.readSoon() } }
            if AudioObjectAddPropertyListenerBlock(id, &running, .main, b) == noErr { processBlocks[id] = b }
        }
    }

    private func readSoon() {
        recheck?.cancel()
        recheck = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            self?.read()
        }
    }

    /// The processes that are recording now, other than Boro: (pid, bundle id, executable).
    nonisolated static func recorders() -> [(pid: pid_t, bundle: String, path: String)] {
        let me = ProcessInfo.processInfo.processIdentifier
        var out: [(pid_t, String, String)] = []
        for p in CameraGuard.audioProcesses() {
            var running = address(kAudioProcessPropertyIsRunningInput)
            var on: UInt32 = 0
            var size = UInt32(MemoryLayout<UInt32>.size)
            guard AudioObjectGetPropertyData(p, &running, 0, nil, &size, &on) == noErr, on != 0 else { continue }
            var pidAddress = address(kAudioProcessPropertyPID)
            var pid: pid_t = 0
            size = UInt32(MemoryLayout<pid_t>.size)
            guard AudioObjectGetPropertyData(p, &pidAddress, 0, nil, &size, &pid) == noErr, pid != me else { continue }
            var bundleAddress = address(kAudioProcessPropertyBundleID)
            var cf: Unmanaged<CFString>?
            size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            let bundle = AudioObjectGetPropertyData(p, &bundleAddress, 0, nil, &size, &cf) == noErr ? (cf?.takeRetainedValue() as String?) ?? "" : ""
            var buf = [CChar](repeating: 0, count: 4096)
            let path = proc_pidpath(pid, &buf, UInt32(buf.count)) > 0 ? String(cString: buf) : ""
            out.append((pid, bundle, path))
        }
        return out
    }

    private func read() {
        lastRead = Date()
        // A process can keep its input "running" with no device on; the hardware has the last word.
        let found = CameraGuard.anyInputDeviceRunning() ? Self.recorders() : []
        raw = TalkRules.kind(recording: found.map { ($0.bundle, $0.path) })
        let talker = found.first { TalkRules.kind(bundle: $0.bundle, path: $0.path) == raw && raw != .none }
        app = talker.flatMap { t in
            TalkRules.callHelpers.contains((t.path as NSString).lastPathComponent) ? nil : CameraGuard.appName(pid: t.pid, bundle: t.bundle.isEmpty ? nil : t.bundle)
        }
    }

    // MARK: Debug

    /// `talk:<call|meeting|none>` shows a made-up call or meeting, `talk:live` goes back to the real
    /// reading, `talk-dump` writes what is recording now and how it is read.
    static func debug(_ cmd: String) -> Bool {
        let parts = cmd.split(separator: ":", maxSplits: 1).map(String.init)
        switch parts.first {
        case "talk":
            let w = CallWatch.shared
            w.sim = parts.count > 1 ? TalkKind(rawValue: parts[1]) : nil
            if w.sim == nil { w.read() }
            CharacterEngine.shared.tick()
            return true
        case "talk-dump":
            let w = CallWatch.shared
            w.read()
            let lines = recorders().map { "\($0.bundle.isEmpty ? "-" : $0.bundle)  \(TalkRules.kind(bundle: $0.bundle, path: $0.path).rawValue)  \($0.path)" }
            let text = (["raw \(w.raw.rawValue)  shown \(w.tracker.shown.rawValue)  app \(w.app ?? "-")  input running \(CameraGuard.anyInputDeviceRunning())"]
                        + lines).joined(separator: "\n") + "\n"
            try? FileManager.default.createDirectory(at: DebugChannel.snapshotDir, withIntermediateDirectories: true)
            try? text.write(to: DebugChannel.snapshotDir.appendingPathComponent("talk.txt"), atomically: true, encoding: .utf8)
            return true
        default:
            return false
        }
    }
}
