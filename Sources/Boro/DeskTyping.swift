import AppKit
import ApplicationServices

// MARK: feat/desk-typing: the character keeps clear of where you type
//
// Out on the desktop the character stands on the Dock's edge. Type in a text field down there and it would
// stand on your words: so it steps aside, and stays on its side of that place while you type
// (DeskCharacter.watchTyping).
//
// Battery: nothing runs for this by itself: no timer, no key listener. Once a second, on the tick the character
// has anyway, and only while it is out, one number is read: how long ago a key was last pressed (macOS keeps
// it; it needs no permission and says nothing about the key). Only if that was a moment ago is the front app
// asked where its text cursor is, and never for the text. That question goes out off the main thread and gives
// up after a quarter of a second, so an app that hangs cannot hold Boro up. Without Accessibility permission
// nothing is asked.
//
// Other apps are not made slower either. Chrome and its relatives, and apps built on them (Electron: VS Code,
// Slack and so on), keep their accessibility support off until something asks, and it costs them memory and
// work once it is on: one question about an element is enough to switch it on. So those apps are never asked
// (`webBuilt`). There, and in an app that does not say where its cursor is, the character goes by the pointer:
// if it rests right beside the character while you type, that is taken for the place (DeskCharacter.typed).

enum DeskTyping {
    /// Where the front app's text is being typed, in screen points (y up). `exact`: the text cursor itself;
    /// otherwise only the text field is known.
    struct Spot: Equatable {
        var rect: CGRect
        var exact: Bool
    }

    /// Seconds since a key was last pressed, in any app.
    static func secondsSinceKey() -> Double {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown)
    }

    /// Boro may ask other apps (Accessibility is allowed, and this is no test copy).
    static var allowed: Bool { !Env.noPermissions && !Env.isolated && AXIsProcessTrusted() }

    /// An app gets this long to answer each question.
    private static let patience: Float = 0.25
    private static let queue = DispatchQueue(label: "app.boroformac.boro.desk-typing", qos: .utility)
    /// A question is out (main thread only): the next one waits for its answer.
    private static var asking = false

    /// Asks the front app where its text cursor is, and calls `done` on the main thread with the answer (nil:
    /// it has none, does not say, or may not be asked). While an answer is still awaited, nothing is asked.
    @MainActor static func locate(_ done: @escaping @MainActor (Spot?) -> Void) {
        guard !asking else { return }
        guard allowed, let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { done(nil); return }
        asking = true
        let pid = app.processIdentifier, bundle = app.bundleURL, top = SafeScreen.primary.frame.maxY
        queue.async {
            let spot = webBuilt(bundle) ? nil : spot(pid: pid, top: top)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    asking = false
                    done(spot)
                }
            }
        }
    }

    /// The text cursor of the app `pid`, or the text field it is in. `top`: the top of the main screen (the
    /// Accessibility API counts down from there).
    static func spot(pid: pid_t, top: CGFloat) -> Spot? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, patience)
        guard let focused = copy(app, kAXFocusedUIElementAttribute), CFGetTypeID(focused) == AXUIElementGetTypeID() else { return nil }
        let el = focused as! AXUIElement
        AXUIElementSetMessagingTimeout(el, patience)
        func flip(_ r: CGRect) -> CGRect { CGRect(x: r.minX, y: top - r.maxY, width: r.width, height: r.height) }

        // The cursor: the place between two letters where the selection starts (what is typed goes there).
        if let range = copy(el, kAXSelectedTextRangeAttribute), CFGetTypeID(range) == AXValueGetTypeID() {
            var r = CFRange()
            if AXValueGetValue(range as! AXValue, .cfRange, &r), r.location >= 0 {
                if let b = bounds(el, CFRange(location: r.location, length: 0)), sound(b) { return Spot(rect: flip(b), exact: true) }
                // An app that has no place for an empty range (Terminal) has one for the letter before it: the
                // cursor is at that letter's far end.
                if r.location > 0, let b = bounds(el, CFRange(location: r.location - 1, length: 1)), sound(b) {
                    return Spot(rect: flip(CGRect(x: b.maxX, y: b.minY, width: 0, height: b.height)), exact: true)
                }
            }
        }
        // No cursor to be had: the text field it is in.
        guard let role = copy(el, kAXRoleAttribute) as? String, textRoles.contains(role), let f = frame(el), sound(f) else { return nil }
        return Spot(rect: flip(f), exact: false)
    }

    private static let textRoles: Set<String> = [kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole]

    /// Apps that are built on a browser engine, by where they are installed (on `queue` only): each is looked at once.
    private static var webBuiltApps: [String: Bool] = [:]

    /// The app is Chrome or a relative of it, or is built on one (Electron, CEF): it has the engine's framework
    /// inside. Such an app is never asked anything (see the top of this file).
    private static func webBuilt(_ bundle: URL?) -> Bool {
        guard let bundle else { return false }
        if let known = webBuiltApps[bundle.path] { return known }
        let web = isWebBuilt(frameworks: bundle.appendingPathComponent("Contents/Frameworks", isDirectory: true))
        webBuiltApps[bundle.path] = web
        return web
    }

    /// `frameworks`: an app's Contents/Frameworks folder.
    static func isWebBuilt(frameworks: URL) -> Bool {
        let fm = FileManager.default
        let names = (try? fm.contentsOfDirectory(atPath: frameworks.path)) ?? []
        return names.contains { n in
            // Electron and CEF by name; their helper for web pages; a browser's own "<Name> Framework" with its helpers inside.
            n == "Electron Framework.framework" || n == "Chromium Embedded Framework.framework" || n.hasSuffix("Helper (Renderer).app")
                || (n.hasSuffix(" Framework.framework") && fm.fileExists(atPath: frameworks.appendingPathComponent(n).appendingPathComponent("Helpers").path))
        }
    }

    /// A place that can be on a screen: it has a height, and it is not the nothing some apps answer with.
    private static func sound(_ r: CGRect) -> Bool {
        r.minX.isFinite && r.minY.isFinite && r.width.isFinite && r.height.isFinite && r.height >= 2 && r.width >= 0 && !(r.minX == 0 && r.minY == 0 && r.width == 0)
    }

    private static func copy(_ el: AXUIElement, _ name: String) -> CFTypeRef? {
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, name as CFString, &v) == .success else { return nil }
        return v
    }

    private static func bounds(_ el: AXUIElement, _ range: CFRange) -> CGRect? {
        var r = range, v: CFTypeRef?
        guard let arg = AXValueCreate(.cfRange, &r),
              AXUIElementCopyParameterizedAttributeValue(el, kAXBoundsForRangeParameterizedAttribute as CFString, arg, &v) == .success,
              let v, CFGetTypeID(v) == AXValueGetTypeID() else { return nil }
        var rect = CGRect.zero
        return AXValueGetValue(v as! AXValue, .cgRect, &rect) ? rect : nil
    }

    private static func frame(_ el: AXUIElement) -> CGRect? {
        guard let p = copy(el, kAXPositionAttribute), let s = copy(el, kAXSizeAttribute),
              CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
        var origin = CGPoint.zero, size = CGSize.zero
        guard AXValueGetValue(p as! AXValue, .cgPoint, &origin), AXValueGetValue(s as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: origin, size: size)
    }
}
