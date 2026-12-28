import AppKit
import SwiftUI
import Observation

// MARK: feat/extras - a message of your own on the boro ("In a meeting", "Back at 3"), and greetings.
// Movement is done by Core Animation in the window server, so a moving message costs Boro nothing.

struct BoroMessage: Codable, Equatable {
    enum Motion: String, Codable, CaseIterable, Identifiable {
        case still, scroll, pulse, bounce
        var id: String { rawValue }
        var title: String { rawValue.capitalized }
    }
    static let colours: [(String, NSColor)] = [("white", .white), ("red", .systemRed), ("orange", .systemOrange), ("yellow", .systemYellow), ("green", .systemGreen),
                                               ("teal", .systemTeal), ("blue", .systemBlue), ("purple", .systemPurple), ("pink", .systemPink)]
    static let maxLength = 80

    var text = ""
    var colour = "white"
    var motion = Motion.still
    var on = false

    var nsColour: NSColor { Self.colours.first { $0.0 == colour }?.1 ?? .white }
    var trimmed: String { text.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces) }

    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        text = String(((try? c.decodeIfPresent(String.self, forKey: .text)) ?? "").prefix(Self.maxLength))
        colour = (try? c.decodeIfPresent(String.self, forKey: .colour)) ?? "white"
        motion = (try? c.decodeIfPresent(Motion.self, forKey: .motion)) ?? .still
        on = (try? c.decodeIfPresent(Bool.self, forKey: .on)) ?? false
    }
}

@Observable @MainActor
final class MessageStore {
    static let shared = MessageStore()
    private static let capsule = "message"
    var message = BoroMessage() {
        didSet {
            guard message != oldValue else { return }
            if message.text.count > BoroMessage.maxLength { message.text = String(message.text.prefix(BoroMessage.maxLength)) }
            if let d = try? JSONEncoder().encode(message) { ToolsStore.write(d, to: ToolsStore.url("message.json")) }
            sync()
        }
    }

    func start() {
        if let saved = ToolsStore.read(BoroMessage.self, "message.json") { message = saved }
        sync()
    }

    /// Shown inside the closed boro. A camera notch has no room for text in the middle, so there it is a capsule beside it.
    var inPill: BoroMessage? { message.on && !message.trimmed.isEmpty && !HardwareNotch.present ? message : nil }

    private func sync() {
        if message.on, !message.trimmed.isEmpty, HardwareNotch.present {
            ActivityCenter.start(id: Self.capsule, symbol: "text.bubble.fill", text: message.trimmed, tint: Color(nsColor: message.nsColour), pulsing: message.motion != .still)
        } else { ActivityCenter.end(id: Self.capsule) }
    }
}

/// One line of text, still or moving. Falls back to still with Reduce Motion.
struct MessageLine: NSViewRepresentable {
    var message: BoroMessage
    var size: CGFloat = 12
    var reduceMotion = false

    final class LineView: NSView {
        private let line = CATextLayer()
        private var shown: (BoroMessage, CGFloat, CGSize, Bool)?
        var message = BoroMessage()
        var size: CGFloat = 12
        var still = false

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            layer?.masksToBounds = true
            line.contentsScale = 2
            line.truncationMode = .end
            line.alignmentMode = .center
            layer?.addSublayer(line)
        }
        required init?(coder: NSCoder) { fatalError() }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func layout() { super.layout(); update() }
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); shown = nil; update() }

        func update() {
            guard bounds.width > 0 else { return }
            if let s = shown, s == (message, size, bounds.size, still) { return }
            shown = (message, size, bounds.size, still)
            let font = NSFont.systemFont(ofSize: size, weight: .semibold)
            let text = message.trimmed as NSString
            let wide = ceil(text.size(withAttributes: [.font: font]).width) + 2
            let high = ceil(font.ascender - font.descender)
            let y = (bounds.height - high) / 2
            CATransaction.begin(); CATransaction.setDisableActions(true)
            line.removeAllAnimations()
            line.opacity = 1
            line.font = font
            line.fontSize = size
            line.foregroundColor = message.nsColour.cgColor
            line.string = text
            // Text wider than the boro always scrolls, so all of it can be read.
            let scroll = !still && (message.motion == .scroll || wide > bounds.width)
            line.frame = scroll ? CGRect(x: 0, y: y, width: wide, height: high) : CGRect(x: 0, y: y, width: bounds.width, height: high)
            CATransaction.commit()
            guard !still else { return }
            if scroll {
                let a = CABasicAnimation(keyPath: "position.x")
                a.fromValue = bounds.width + wide / 2; a.toValue = -wide / 2
                a.duration = CFTimeInterval((bounds.width + wide) / 34)
                a.repeatCount = .infinity
                line.add(a, forKey: "move")
            } else if message.motion == .pulse {
                let a = CABasicAnimation(keyPath: "opacity")
                a.fromValue = 1; a.toValue = 0.35; a.duration = 1.1; a.autoreverses = true; a.repeatCount = .infinity
                a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                line.add(a, forKey: "move")
            } else if message.motion == .bounce {
                let a = CABasicAnimation(keyPath: "transform.translation.y")
                a.fromValue = -1.5; a.toValue = 1.5; a.duration = 0.6; a.autoreverses = true; a.repeatCount = .infinity
                a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                line.add(a, forKey: "move")
            }
        }
    }

    func makeNSView(context: Context) -> LineView { LineView(frame: .zero) }
    func updateNSView(_ v: LineView, context: Context) {
        v.message = message; v.size = size; v.still = reduceMotion
        v.update()
    }
}

struct MessageToolView: View {
    let theme: Theme
    @Bindable private var store = MessageStore.shared
    @FocusState private var focused: Bool
    private let ideas = ["In a meeting", "Recording", "Back in 5 minutes", "Deep work", "Please do not disturb"]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                ToolField(theme: theme, placeholder: "Write a message for the boro", text: $store.message.text, symbol: "text.bubble", focus: $focused) { store.message.on = true }
                ToolPill(theme: theme, title: store.message.on ? "On" : "Show", symbol: store.message.on ? "eye.fill" : "eye", prominent: store.message.on) { store.message.on.toggle() }
                    .disabled(store.message.trimmed.isEmpty)
            }
            HStack(spacing: 5) {
                ForEach(ideas, id: \.self) { i in ToolPill(theme: theme, title: i, verbatim: true) { store.message.text = i } }
            }
            HStack(spacing: 8) {
                ForEach(BoroMessage.colours, id: \.0) { c in
                    Button { store.message.colour = c.0 } label: {
                        Circle().fill(Color(nsColor: c.1)).frame(width: 18, height: 18)
                            .overlay(Circle().strokeBorder(theme.cardStroke, lineWidth: 0.5))
                            .padding(3).overlay(Circle().strokeBorder(store.message.colour == c.0 ? theme.accent : .clear, lineWidth: 2))
                    }
                    .buttonStyle(PressScaleStyle()).help(c.0.capitalized).accessibilityLabel(c.0.capitalized)
                }
                Spacer()
                ForEach(BoroMessage.Motion.allCases) { m in ToolPill(theme: theme, title: m.title, selected: store.message.motion == m) { store.message.motion = m } }
            }
            Spacer(minLength: 0)
            MessageLine(message: store.message.trimmed.isEmpty ? sample : store.message, reduceMotion: Look.shared.reduceMotion)
                .padding(.horizontal, 14).frame(width: 220, height: 32).background(Capsule().fill(.black))
                .overlay(Capsule().strokeBorder(theme.cardStroke, lineWidth: 0.5))
                .frame(maxWidth: .infinity)
            Spacer(minLength: 0)
            Text(HardwareNotch.present ? "Shows in a capsule beside the notch. Live capsules must be on in Settings." : "Shows in the closed boro while nothing else needs the space.")
                .font(.system(size: 10)).foregroundStyle(theme.tertiary)
        }
    }

    private var sample: BoroMessage { var m = store.message; m.text = "Your message"; return m }
}

// MARK: - Greetings

/// "Good morning" once per part of the day, when Boro starts or the Mac wakes. Off by default.
@MainActor
final class Greeter {
    static let shared = Greeter()
    private var observer: NSObjectProtocol?
    private static let key = "GreetedFor"

    func apply(on: Bool) {
        let ws = NSWorkspace.shared.notificationCenter
        if on, observer == nil {
            observer = ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { Greeter.shared.greetSoon() }
            }
            greetSoon()
        } else if !on, let o = observer {
            ws.removeObserver(o)
            observer = nil
        }
    }

    static func part(hour: Int) -> (name: String, symbol: String) {
        switch hour {
        case 5..<12: ("Good morning", "sun.horizon.fill")
        case 12..<18: ("Good afternoon", "sun.max.fill")
        case 18..<23: ("Good evening", "sunset.fill")
        default: ("Good night", "moon.stars.fill")
        }
    }

    private func greetSoon() {
        Task {
            try? await Task.sleep(for: .seconds(4))   // let the desktop and Wi-Fi settle first
            greet()
        }
    }

    func greet(now: Date = Date(), force: Bool = false) {
        guard AppSettings.shared.prefs.extras.greetings || force else { return }
        let p = Self.part(hour: Calendar.current.component(.hour, from: now))
        let stamp = ScreenLog.key(now) + p.name
        guard force || Env.defaults.string(forKey: Self.key) != stamp else { return }
        Env.defaults.set(stamp, forKey: Self.key)
        let first = NSFullUserName().split(separator: " ").first.map(String.init) ?? ""
        let next = CalendarService.shared.nextStart.flatMap { s in
            Calendar.current.isDateInToday(s) ? CalendarService.shared.nextTitle.map { "\($0), \(s.formatted(date: .omitted, time: .shortened))" } : nil
        }
        BoroModel.shared.enqueue(Peek(symbol: p.symbol, title: first.isEmpty ? p.name : "\(L(p.name)), \(first)",
                                        subtitle: next ?? now.formatted(.dateTime.weekday(.wide).day().month(.wide)), tint: .yellow, duration: 4, prominent: true))
    }
}
