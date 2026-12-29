import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ExpandedContent: View {
    let theme: Theme
    /// MARK: wip/cinema-h: the old page leaves almost at once and the new one fades in a moment
    /// later, so two pages are never drawn over each other (the "ghost" of the previous tab).
    static let pageTransition = AnyTransition.asymmetric(
        insertion: .opacity.animation(.easeOut(duration: 0.16).delay(0.05)),
        removal: .opacity.animation(.easeIn(duration: 0.05)))
    private let model = BoroModel.shared
    private let settings = AppSettings.shared

    var body: some View {
        VStack(spacing: 0) {
            TopRow(theme: theme)
                .frame(height: 30)
                .padding(.top, 4)
            switch model.page {
            case .clipboard:
                ClipboardView(theme: theme)
                    .padding(.top, 10)
                    .padding(.bottom, 16)
                    .transition(Self.pageTransition)
            case .prompter:
                PrompterPage(theme: theme)
                    .padding(.top, 10)
                    .transition(Self.pageTransition)
            case .tools:   // MARK: feat/productivity
                ToolsPage(theme: theme)
                    .padding(.top, 10)
                    .transition(Self.pageTransition)
            case .today:
                TodayView(theme: theme)
                    .padding(.top, 10)
                    .transition(Self.pageTransition)
            case .system: // MARK: feat/system-media
                SystemPage(theme: theme)
                    .padding(.top, 10)
                    .padding(.bottom, 16)
                    .transition(Self.pageTransition)
            case .dev: // MARK: feat/claude-dev
                DevPage(theme: theme)
                    .padding(.top, 10)
                    .transition(Self.pageTransition)
            case .tasks: // MARK: feat/tasks
                TasksPage(theme: theme)
                    .padding(.top, 10)
                    .transition(Self.pageTransition)
            case .apps: // MARK: feat/apps
                AppsPage(theme: theme)
                    .padding(.top, 10)
                    .transition(Self.pageTransition)
            case .shelf:
                ShelfView(theme: theme)
                    .frame(height: 178)
                    .padding(.top, 8)
                    .transition(Self.pageTransition)
                Spacer(minLength: 0)
            default:
                Group {
                    switch model.page {
                    case .mirror: MirrorView(theme: theme)
                    case .volume: SoundPage(theme: theme) // MARK: feat/system-media
                    case .brightness: SliderPage(theme: theme, kind: .brightness)
                    default:
                        // MARK: wip/character: the character stands on the left of Home. Its column
                        // (the view and this gap) is BoroMetrics.characterColumn, which the boro adds
                        // to its width, so the cards are as wide as they are without the character.
                        HStack(spacing: 8) {
                            if CharacterEngine.shared.showing {
                                // As tall as the cards beside it (the row is 132 pt), centred in its column.
                                CharacterRig(darkBackdrop: theme.dark, fitArt: true)
                                    .frame(width: BoroMetrics.characterColumn - 8)
                                    .transition(.opacity.combined(with: .scale(scale: 0.6, anchor: .bottom)))
                            }
                            // Shadow clones: while Claude Code subagents run, their clones take over
                            // the cards area (one cell each); the cards come back once they are gone.
                            if CharacterEngine.shared.clonesShowing {
                                CloneStrip()
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                    .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .leading)))
                            } else {
                                CardsRow(theme: theme)
                                    .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .trailing)))
                            }
                        }
                    }
                }
                .frame(height: 132)
                .padding(.top, 8)
                .transition(Self.pageTransition)
                // feat/ink: a task is waiting for you: say so on Home, one click from the answer.
                if model.page == .widgets, HomeNeeds.showing {
                    HomeNeeds(theme: theme)
                        .padding(.top, HomeNeeds.gap)
                        .transition(Self.pageTransition)
                }
                BottomRow(theme: theme)
                    .frame(height: 39)
                    .padding(.top, 10)
                    .transition(Self.pageTransition)
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 26)
    }
}

// MARK: - Top row

struct IconButton: View {
    let symbol: String
    let theme: Theme
    var active = false
    var help: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .regular))
                .foregroundStyle(active || hover ? theme.ink : theme.ink2)
                .frame(width: 28, height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(active ? theme.select : (hover ? theme.fill : Color.clear))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(L(help))
        .accessibilityLabel(L(help))
    }
}

struct TopRow: View {
    let theme: Theme
    private let model = BoroModel.shared
    private let settings = AppSettings.shared

    /// Width at the top centre that must stay clear (a hardware notch, or a black notch shape).
    /// 0 on Macs without a notch. Features that draw a notch can raise it via `extraReserve`.
    @MainActor static var extraReserve: CGFloat = 0
    @MainActor static var centreReserve: CGFloat {
        var r = extraReserve
        if let s = BoroScreen.shared.current, s.safeAreaInsets.top > 0, // MARK: feat/extras
           let l = s.auxiliaryTopLeftArea, let rr = s.auxiliaryTopRightArea {
            r = max(r, s.frame.width - l.width - rr.width + 16)
        }
        return r
    }

    // feat/apps: the row is Settings, Apps, Volume, Tasks and Bots, then Home | Clipboard | Shelf and the
    // quick-launch icons. Everything that used to sit here as well (Launchpad, Edit layout, Brightness,
    // Keep awake, Dark / Light, Mirror, Teleprompter, Developer, and the More menu that caught what did
    // not fit) is a tile on the Apps page, so the row is the same on every Mac and has room to spare.
    var body: some View {
        let reserve = Self.centreReserve
        if reserve > 0 {
            // Two equal halves around a clear centre gap, each compacting itself to fit.
            HStack(spacing: 0) {
                ViewThatFits(in: .horizontal) { tools(dense: false); tools(dense: true); tools(dense: true, bots: false) }
                    .frame(maxWidth: .infinity, alignment: .leading)
                Color.clear.frame(width: reserve, height: 1)
                ViewThatFits(in: .horizontal) {
                    trailing(apps: 4); trailing(apps: 2); trailing(apps: 0)
                    trailing(apps: 0, labels: .selected); trailing(apps: 0, labels: .none)
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
        } else {
            ViewThatFits(in: .horizontal) {
                row(dense: false, apps: 4)
                row(dense: false, apps: 2)
                row(dense: true, apps: 0)
                row(dense: true, apps: 0, labels: .selected)
            }
        }
    }

    private func row(dense: Bool, apps: Int, labels: TabSwitch.Labels = .all) -> some View {
        HStack(spacing: 2) {
            tools(dense: dense)
            Spacer(minLength: 8)
            trailing(apps: apps, labels: labels)
        }
    }

    private func trailing(apps: Int, labels: TabSwitch.Labels = .all) -> some View {
        HStack(spacing: 8) {
            TabSwitch(theme: theme, labels: labels)
            if apps > 0 {
                HStack(spacing: 8) {
                    ForEach(Array(settings.prefs.quickLaunch.prefix(apps)), id: \.self) { id in
                        QuickLaunchIcon(bundleID: id)
                    }
                }
                .padding(.leading, 4)
            }
        }
        .fixedSize()
    }

    /// The five ways in. Dense packs them closer (25 pt each, no gaps) for a narrow half beside a notch.
    /// Without Bots is the last resort for a half narrower than any Mac has today; the Bots window is
    /// then still a key press (⌃⌥B), the menu bar icon or the row of bots on the Tasks page away.
    private func tools(dense: Bool, bots: Bool = true) -> some View {
        let p = model.page
        return HStack(spacing: dense ? 0 : 2) { Group {
            IconButton(symbol: "gearshape", theme: theme, help: "Settings") { AppDelegate.shared?.showSettings() }
            // The grid of everything else. Lit while a page that is reached through it is open: one press goes back to the grid.
            IconButton(symbol: "square.grid.2x2", theme: theme, active: p == .apps || BoroApps.pages.contains(p), help: "Apps") { BoroApps.toggleGrid() }
            IconButton(symbol: VolumeControl.shared.muted ? "speaker.slash" : "speaker.wave.2", theme: theme,
                       active: p == .volume, help: "Volume") { toggle(.volume) }
            TasksButton(theme: theme) // MARK: feat/tasks (its dot says when a task needs you)
            if bots { BotsButton(theme: theme) } // MARK: feat/bots (the way into the Bots window; its dot says when a bot needs you)
        }.frame(width: dense ? 25 : nil) }
        .padding(.horizontal, 3).frame(height: 28)
        .background(Capsule().fill(theme.fill))
        .fixedSize()
    }

    private func toggle(_ p: ExpandedPage) {
        withAnimation(BoroModel.openSpring) {
            model.editing = false
            model.page = model.page == p ? .widgets : p
        }
    }
}

struct QuickLaunchIcon: View {
    let bundleID: String
    @State private var hover = false
    private var url: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) }

    var body: some View {
        if let url {
            Button {
                NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
                BoroModel.shared.setExpanded(false)
            } label: {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                    .resizable().frame(width: 22, height: 22)
                    .scaleEffect(hover ? 1.15 : 1)
                    .animation(.spring(response: 0.25, dampingFraction: 0.6), value: hover)
            }
            .buttonStyle(.plain)
            .onHover { hover = $0 }
            .help(FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: ""))
        }
    }
}

// MARK: - Cards row

struct CardsRow: View {
    let theme: Theme
    private let model = BoroModel.shared
    private let settings = AppSettings.shared
    private let np = NowPlaying.shared

    private var cards: [CardKind] {
        settings.visibleCards.filter { $0 != .nowPlaying || np.hasMedia || model.editing }
    }

    var body: some View {
        let cards = self.cards
        GeometryReader { geo in
            let spacing: CGFloat = 10
            let weights = cards.map { $0 == .nowPlaying ? 2.0 : 1.0 }
            let total = weights.reduce(0, +)
            let fitting = total > 0 ? (geo.size.width - spacing * CGFloat(max(cards.count - 1, 0))) / total : 0
            let unit = CardScroll<EmptyView>.unit(fitting, cards: cards) // MARK: feat/extras
            // MARK: wip/character: beside the character the scrolled cards are clipped, so they never slide over it.
            CardScroll(on: unit > fitting, clip: CharacterEngine.shared.showing) { HStack(spacing: spacing) {
                if cards.isEmpty {
                    Text(model.editing ? "All cards hidden. Add them back below." : "No cards. Open edit mode to add some.")
                        .font(.system(size: 12)).foregroundStyle(theme.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                ForEach(Array(cards.enumerated()), id: \.element) { idx, kind in
                    CardContainer(kind: kind, theme: theme, index: idx, count: cards.count) {
                        switch kind {
                        case .nowPlaying: NowPlayingCard(theme: theme)
                        case .weather: WeatherCard(theme: theme)
                        case .calendar: CalendarCard(theme: theme)
                        case .timer: TimerCard(theme: theme)
                        case .football: FootballCard(theme: theme)
                        case .claude: ClaudeUsageCard(theme: theme) // MARK: feat/claude-dev
                        // MARK: feat/extras
                        case .system: SystemCard(theme: theme)
                        case .clips: ClipsCard(theme: theme)
                        case .note: NoteCard(theme: theme)
                        case .screenTime: ScreenTimeCard(theme: theme)
                        }
                    }
                    .frame(width: unit * weights[idx])
                    .transition(.scale(scale: 0.85).combined(with: .opacity))
                }
            } }
        }
    }
}

struct CardContainer<Content: View>: View {
    let kind: CardKind
    let theme: Theme
    let index: Int
    let count: Int
    @ViewBuilder let content: () -> Content
    private let model = BoroModel.shared
    @State private var wiggle = false
    @State private var dropTarget = false
    @State private var appeared = false
    @State private var hover = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            content()
                .padding(12)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(
                    RoundedRectangle(cornerRadius: Ink.radius, style: .continuous)
                        .fill(theme.fill.opacity(hover && AppSettings.shared.prefs.polish ? 1.4 : 1))
                        .overlay(RoundedRectangle(cornerRadius: Ink.radius, style: .continuous)
                            .strokeBorder(theme.ink.opacity(dropTarget ? 0.5 : 0), lineWidth: 1.5))
                )
                .opacity(model.editing ? 0.5 : 1)
                .allowsHitTesting(!model.editing)

            if model.editing {
                Button {
                    withAnimation(BoroModel.openSpring) { AppSettings.shared.hide(kind) }
                } label: {
                    Image(systemName: "minus.circle.fill")
                        .font(.system(size: 17))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, Color(white: 0.45))
                }
                .buttonStyle(.plain)
                .offset(x: -6, y: -6)
                .help("Remove \(kind.title)")
                .transition(.scale.combined(with: .opacity))

                HStack(spacing: 10) {
                    if index > 0 { arrow("chevron.left", -1) }
                    if index < count - 1 { arrow("chevron.right", 1) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .transition(.opacity)
            }
        }
        .rotationEffect(.degrees(model.editing ? (wiggle ? 0.8 : -0.8) : 0))
        // Cards stagger in on expand (35 ms apart).
        .opacity(appeared ? 1 : 0)
        .offset(y: appeared ? 0 : 10)
        .scaleEffect(appeared ? 1 : 0.96, anchor: .top)
        .onAppear {
            guard AppSettings.shared.prefs.polish, !Look.shared.reduceMotion else { appeared = true; return }
            withAnimation(.spring(response: 0.42, dampingFraction: 0.78).delay(0.06 + Double(index) * 0.035)) { appeared = true }
        }
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
        .onChange(of: model.editing, initial: true) { _, on in
            if on {
                withAnimation(.easeInOut(duration: 0.14).repeatForever(autoreverses: true).delay(Double(index) * 0.03)) { wiggle = true }
            } else {
                withAnimation(.easeOut(duration: 0.1)) { wiggle = false }
            }
        }
        .onDrag {
            NSItemProvider(object: kind.rawValue as NSString)
        }
        .onDrop(of: [.text], isTargeted: $dropTarget) { providers in
            guard model.editing, let p = providers.first else { return false }
            _ = p.loadObject(ofClass: NSString.self) { obj, _ in
                guard let raw = obj as? String, let src = CardKind(rawValue: raw) else { return }
                Task { @MainActor in
                    withAnimation(BoroModel.openSpring) { AppSettings.shared.move(src, before: kind) }
                }
            }
            return true
        }
    }

    private func arrow(_ symbol: String, _ delta: Int) -> some View {
        Button {
            withAnimation(BoroModel.openSpring) { AppSettings.shared.move(kind, by: delta) }
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(theme.primary)
                .frame(width: 30, height: 30)
                .background(Circle().fill(theme.dark ? Color(white: 0.28) : Color(white: 0.88)))
                .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
        }
        .buttonStyle(.plain)
        .help(delta < 0 ? "Move left" : "Move right")
    }
}

// MARK: - Cards

struct NowPlayingCard: View {
    let theme: Theme
    private let np = NowPlaying.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            InkCardLabel(theme: theme, title: np.hasMedia && !np.isPlaying ? "Paused" : "Playing", symbol: "waveform")
            Spacer(minLength: 0)
            HStack(spacing: 11) {
                ArtworkView(image: np.artwork, size: 42, corner: 8)
                    .onTapGesture { openPlayer() }
                VStack(alignment: .leading, spacing: 1) {
                    Text(np.hasMedia ? np.title : "Nothing playing")
                        .font(.system(size: 14, weight: .medium)).foregroundStyle(theme.ink).lineLimit(1)
                    Text(np.artist)
                        .font(.system(size: 12)).foregroundStyle(theme.ink2).lineLimit(1)
                }
                .layoutPriority(1)
                Spacer(minLength: 0)
                HStack(spacing: 0) {
                    control("backward.fill", 11, quiet: true) { np.send(.previous) }
                    control(np.isPlaying ? "pause.fill" : "play.fill", 15) { np.send(.togglePlayPause) }
                    control("forward.fill", 11, quiet: true) { np.send(.next) }
                }
            }
            ProgressLine(theme: theme)
                .frame(height: 2)
                .padding(.top, 12)
        }
    }

    private func openPlayer() {
        guard !np.bundleID.isEmpty else { return }
        Shortcuts.openApp(np.bundleID)
    }

    private func control(_ s: String, _ size: CGFloat, quiet: Bool = false, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: s)
                .font(.system(size: size, weight: .regular))
                .foregroundStyle(quiet ? theme.ink2 : theme.ink)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 23, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle())
    }
}

struct PressScaleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.86 : 1)
            .animation(.spring(response: 0.2, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

struct ProgressLine: View {
    let theme: Theme
    private let np = NowPlaying.shared
    var body: some View {
        TimelineView(.periodic(from: .now, by: np.isPlaying ? 1 : 3600)) { _ in
            GeometryReader { g in
                let frac = np.duration > 0 ? min(max(np.elapsed / np.duration, 0), 1) : 0
                ZStack(alignment: .leading) {
                    Capsule().fill(theme.ink.opacity(0.13))
                    Capsule().fill(AppSettings.shared.prefs.musicColors && !theme.flat ? Look.shared.musicPrimary : theme.ink.opacity(0.92))
                        .frame(width: g.size.width * frac)
                        .animation(.easeInOut(duration: 0.8), value: Look.shared.paletteKey)
                }
            }
        }
    }
}

struct WeatherCard: View {
    let theme: Theme
    private let w = Weather.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            InkCardLabel(theme: theme, title: w.city.isEmpty ? "Weather" : w.city, symbol: w.symbol, verbatim: !w.city.isEmpty)
            Spacer(minLength: 0)
            if let t = w.temperature {
                InkFigure(theme: theme, value: "\(Int(t.rounded()))°", line: line)
            } else {
                Text(L(w.status)).font(.system(size: 11.5)).foregroundStyle(theme.ink2).lineLimit(3)
                Spacer(minLength: 0)
            }
        }
    }

    /// The sky in a word, then the day's high and low.
    private var line: String {
        let sky = L(w.condition, in: "weather")
        guard let h = w.high, let l = w.low else { return sky }
        return "\(sky) · \(Int(h.rounded()))° / \(Int(l.rounded()))°"
    }
}

struct CalendarCard: View {
    let theme: Theme
    private let cal = CalendarService.shared

    var body: some View {
        let now = Date()
        VStack(alignment: .leading, spacing: 0) {
            // The date is the card's name: the menu bar has it too, but this is where the eye goes for "what is next".
            InkCardLabel(theme: theme, title: now.formatted(.dateTime.weekday(.abbreviated).day()), symbol: "calendar", verbatim: true)
            Spacer(minLength: 0)
            if cal.accessDenied {
                Text("Allow Calendar access in System Settings").font(.system(size: 11)).foregroundStyle(theme.ink2).lineLimit(3)
            } else if let t = cal.nextTitle {
                // Counts down when the event is close; refreshed once a minute, only while the card is on screen.
                TimelineView(.everyMinute) { line in
                    let left = cal.nextStart.flatMap { EventCountdown.text(to: $0, now: line.date) }
                    InkFigure(theme: theme, value: cal.nextTime ?? "", line: [t, left].compactMap { $0 }.joined(separator: " · "))
                }
            } else {
                InkFigure(theme: theme, value: now.formatted(.dateTime.day()), line: L("No more events"))
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { Shortcuts.openApp("com.apple.iCal"); BoroModel.shared.setExpanded(false) }
    }
}

struct TimerCard: View {
    let theme: Theme
    private let timer = FocusTimer.shared
    private var match: Bool { AppSettings.shared.prefs.focusMatch && !sessions }
    private var sessions: Bool { AppSettings.shared.prefs.extras.pomodoro } // MARK: feat/extras

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // The controls sit where the other cards have their sign; the white one starts and pauses.
            InkCardLabel(theme: theme, title: match || sessions ? timer.phaseLabel : "Focus") {
                HStack(spacing: 4) {
                    if match { InkMini(theme: theme, symbol: "exclamationmark.bubble", help: "Log a Distraction") { FocusMatch.shared.distraction() } }
                    InkMini(theme: theme, symbol: "arrow.counterclockwise", help: match ? "Stop (an early stop counts as a Distraction)" : "Reset") { withAnimation { timer.reset() } }
                    InkMini(theme: theme, symbol: timer.running ? "pause.fill" : "play.fill", help: timer.running ? "Pause" : "Start focus timer", filled: true) { withAnimation { timer.toggle() } }
                }
            }
            Spacer(minLength: 0)
            Text(timer.label)
                .font(.system(size: 27).monospacedDigit()).tracking(-0.8).foregroundStyle(theme.ink)
                .contentTransition(.numericText(countsDown: true))
            if match {
                Text("\(FocusMatch.shared.today.focus)–\(FocusMatch.shared.today.distractions)")
                    .font(.system(size: 11.5).monospacedDigit()).foregroundStyle(theme.ink2)
                    .help(FocusMatch.shared.scoreLine)
            }
            // How far along it is, as the line under the number.
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(theme.ink.opacity(0.13))
                    Capsule().fill(theme.ink.opacity(timer.resting ? 0.5 : 0.92)).frame(width: g.size.width * timer.progress)
                        .animation(.linear(duration: 1), value: timer.progress)
                }
            }
            .frame(height: 2)
            .padding(.top, 8)
        }
    }
}

// MARK: - Bottom row (lyrics + shortcut chips, or edit tray)

struct BottomRow: View {
    let theme: Theme
    private let model = BoroModel.shared
    private let settings = AppSettings.shared

    var body: some View {
        VStack(spacing: 0) {
            InkHair(theme: theme)
            HStack(spacing: 10) {
                if model.editing {
                    EditTray(theme: theme)
                } else {
                    let lyrics = NowPlaying.shared.hasMedia && settings.prefs.lyrics && !Lyrics.shared.lines.isEmpty
                    // The shortcuts as words; as their signs when the words do not fit, or the lyrics need the room.
                    ViewThatFits(in: .horizontal) {
                        if !lyrics { shortcuts(compact: false) }
                        shortcuts(compact: true)
                    }
                    .frame(maxWidth: lyrics ? nil : .infinity, alignment: .leading)
                    if lyrics {
                        LyricsLine(theme: theme).frame(maxWidth: .infinity, alignment: .trailing)
                    } else if settings.prefs.paletteHotkey {
                        SearchHint(theme: theme)
                    } else {
                        LyricsLine(theme: theme).fixedSize()
                    }
                }
            }
            .frame(maxHeight: .infinity)
        }
    }

    private func shortcuts(compact: Bool) -> some View {
        HStack(spacing: compact ? 14 : 18) {
            ForEach(settings.prefs.shortcuts) { ShortcutWord(kind: $0, theme: theme, compact: compact) }
        }
        .fixedSize()
    }
}

/// One shortcut on Home's bottom line: a word, grey until the pointer is on it.
struct ShortcutWord: View {
    let kind: ShortcutKind
    let theme: Theme
    var compact = false
    @State private var hover = false

    var body: some View {
        Button { Shortcuts.run(kind) } label: {
            Group {
                if compact { Image(systemName: kind.symbol).font(.system(size: 12)) }
                else { Text(L(kind.title)).font(.system(size: 12, weight: .medium)) }
            }
            .foregroundStyle(hover ? theme.ink : theme.ink2)
            .frame(height: 26)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle())
        .onHover { hover = $0 }
        .help(L(kind.title))
        .accessibilityLabel(L(kind.title))
    }
}

/// The way to everything else: the command palette, with the keys that open it from anywhere.
struct SearchHint: View {
    let theme: Theme
    @State private var hover = false

    var body: some View {
        Button { CommandPaletteController.shared.toggle() } label: {
            HStack(spacing: 6) {
                Text("Search").font(.system(size: 12, weight: .medium)).foregroundStyle(hover ? theme.ink : theme.ink2)
                KeyCap(theme: theme, text: "⌃⌥K")
            }
            .frame(height: 26)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .fixedSize()
        .help("Search everything Boro can do (⌃⌥K)")
    }
}

/// Shown on Home while a task waits for you: what it is, and one button to the answer.
struct HomeNeeds: View {
    let theme: Theme
    static let height: CGFloat = 38
    static let gap: CGFloat = 8

    @MainActor static var task: BoroTask? { TaskCenter.shared.tasks.first { TaskCenter.shared.needsAnswer($0.id) } }
    @MainActor static var showing: Bool { !BoroModel.shared.editing && task != nil }

    var body: some View {
        if let t = Self.task {
            // An approval that is being held back (the small amber dot) is shown in full before it is answered.
            let held = BoroModel.shared.permissions.contains { $0.taskID == t.id }
            HStack(spacing: 10) {
                Image(systemName: "hand.raised").font(.system(size: 12)).foregroundStyle(theme.ink)
                Text(verbatim: t.title).font(.system(size: 12.5, weight: .medium)).foregroundStyle(theme.ink).lineLimit(1).layoutPriority(1)
                if let q = t.question, !held {
                    Text(verbatim: q).font(.system(size: 12)).foregroundStyle(theme.ink2).lineLimit(1)
                } else {
                    Text("Waiting for your answer").font(.system(size: 12)).foregroundStyle(theme.ink2).lineLimit(1)
                }
                Spacer(minLength: 0)
                InkButton(theme: theme, title: held ? "Review" : "Answer", height: 24) {
                    let m = BoroModel.shared
                    withAnimation(BoroModel.openSpring) {
                        if held { m.revealPermissions = true } else { m.editing = false; m.page = .tasks }
                    }
                    if !held { TaskCenter.shared.markSeen(); TaskCenter.shared.focusTick += 1 }
                }
            }
            .padding(.leading, 14).padding(.trailing, 7).frame(height: Self.height)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.fill))
        }
    }
}

struct Chip: View {
    let kind: ShortcutKind
    let theme: Theme
    let editing: Bool
    var compact = false
    @State private var hover = false

    var body: some View {
        Button {
            if editing {
                withAnimation(BoroModel.openSpring) { AppSettings.shared.prefs.shortcuts.removeAll { $0 == kind } }
                ClipboardStore.shared.updateRunning()
            } else {
                Shortcuts.run(kind)
            }
        } label: {
            HStack(spacing: 4) {
                if editing {
                    Image(systemName: "minus.circle.fill").font(.system(size: 10))
                        .symbolRenderingMode(.palette).foregroundStyle(.white, Color(white: 0.45))
                }
                Image(systemName: kind.symbol).font(.system(size: compact ? 11 : 10, weight: .medium))
                if !compact { Text(L(kind.title)).font(.system(size: 11, weight: .medium)) }
            }
            .foregroundStyle(hover ? theme.primary : theme.primary.opacity(0.85))
            .padding(.horizontal, compact ? 7 : 9)
            .frame(height: 24)
            .background(Capsule().fill(theme.card.opacity(hover ? 1.8 : 1)))
            .overlay(Capsule().strokeBorder(hover ? theme.accent.opacity(0.6) : theme.cardStroke, lineWidth: hover ? 1 : 0.5))
        }
        .buttonStyle(PressScaleStyle())
        .onHover { hover = $0 }
        .help(editing ? "Remove \(kind.title)" : L(kind.title))
    }
}

struct EditTray: View {
    let theme: Theme
    private let settings = AppSettings.shared
    private let model = BoroModel.shared

    var body: some View {
        let hidden = settings.prefs.cardOrder.filter { settings.prefs.hiddenCards.contains($0) }
        let missingChips = ShortcutKind.allCases.filter { !settings.prefs.shortcuts.contains($0) }
        HStack(spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(settings.prefs.shortcuts) { s in
                        Chip(kind: s, theme: theme, editing: true)
                    }
                    if settings.prefs.shortcuts.isEmpty {
                        Text("No shortcuts").font(.system(size: 11)).foregroundStyle(theme.tertiary)
                    }
                }
            }
            if !hidden.isEmpty || !missingChips.isEmpty {
                Menu {
                    if !hidden.isEmpty {
                        Section("Cards") {
                            ForEach(hidden) { c in
                                Button { withAnimation(BoroModel.openSpring) { settings.show(c) } } label: {
                                    Label(L(c.title), systemImage: c.symbol)
                                }
                            }
                        }
                    }
                    if !missingChips.isEmpty {
                        Section("Shortcuts") {
                            ForEach(missingChips) { k in
                                Button {
                                    withAnimation(BoroModel.openSpring) { settings.prefs.shortcuts.append(k) }
                                    ClipboardStore.shared.updateRunning()
                                } label: { Label(L(k.title), systemImage: k.symbol) }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "plus").font(.system(size: 11, weight: .semibold))
                        Text("Add").font(.system(size: 12, weight: .semibold))
                        if !hidden.isEmpty {
                            Text("\(hidden.count)").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                                .padding(.horizontal, 5).background(Capsule().fill(theme.accent))
                        }
                    }
                    .foregroundStyle(theme.primary)
                    .padding(.horizontal, 12).frame(height: 26)
                    .background(Capsule().fill(theme.card.opacity(1.8)))
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Add cards or shortcuts")
            }
            Button {
                withAnimation(BoroModel.openSpring) { model.editing = false }
            } label: {
                Text("Done").font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.onAccent)
                    .padding(.horizontal, 14).frame(height: 26)
                    .background(Capsule().fill(theme.accent))
            }
            .buttonStyle(PressScaleStyle())
        }
    }

    private func addPill(title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: "plus.circle.fill").font(.system(size: 10)).foregroundStyle(.green)
                Image(systemName: symbol).font(.system(size: 10))
                Text(L(title)).font(.system(size: 11, weight: .medium))
            }
            .foregroundStyle(theme.secondary)
            .padding(.horizontal, 9).frame(height: 24)
            .background(Capsule().strokeBorder(theme.tertiary, style: StrokeStyle(lineWidth: 0.8, dash: [3, 2])))
        }
        .buttonStyle(PressScaleStyle())
        .help("Add \(title)")
    }
}

// MARK: - Lyrics

struct LyricsLine: View {
    let theme: Theme
    private let lyrics = Lyrics.shared
    private let np = NowPlaying.shared

    var body: some View {
        if np.hasMedia, !lyrics.lines.isEmpty, AppSettings.shared.prefs.lyrics {
            TimelineView(.periodic(from: .now, by: np.isPlaying ? 0.25 : 3600)) { _ in
                let idx = lyrics.index(at: np.elapsed)
                let current = idx.map { lyrics.lines[$0].text } ?? "♪"
                let next = idx.map { $0 + 1 < lyrics.lines.count ? lyrics.lines[$0 + 1].text : "" } ?? lyrics.lines.first?.text ?? ""
                VStack(alignment: .leading, spacing: 1) {
                    Text(current)
                        .font(.system(size: 13, weight: theme.flat ? .medium : .bold))
                        .foregroundStyle(AppSettings.shared.prefs.musicColors && !theme.flat ? Look.shared.musicPrimary : theme.primary)
                        .lineLimit(1)
                    Text(next)
                        .font(.system(size: 11, weight: .medium)).foregroundStyle(theme.secondary)
                        .lineLimit(1)
                }
                .id(idx ?? -1)
                .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity),
                                        removal: .move(edge: .top).combined(with: .opacity)))
                .animation(.spring(response: 0.4, dampingFraction: 0.85), value: idx)
            }
            .clipped()
        } else if np.hasMedia {
            Text(np.album.isEmpty ? np.artist : np.album)
                .font(.system(size: 11)).foregroundStyle(theme.tertiary).lineLimit(1)
        } else {
            Text(Date().formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                .font(.system(size: 11, weight: .medium)).foregroundStyle(theme.tertiary).lineLimit(1)
        }
    }
}

// MARK: - Volume / brightness page

struct SliderPage: View {
    enum Kind { case volume, brightness }
    let theme: Theme
    let kind: Kind
    private let vol = VolumeControl.shared
    private let bri = BrightnessControl.shared

    var body: some View {
        let value = kind == .volume ? Double(vol.volume) : Double(bri.brightness)
        VStack(spacing: 14) {
            HStack(spacing: 14) {
                Button {
                    if kind == .volume { vol.setMuted(!vol.muted) }
                } label: {
                    Image(systemName: symbol(value))
                        .font(.system(size: 18)).foregroundStyle(theme.primary).frame(width: 28)
                        .contentTransition(.symbolEffect(.replace))
                }.buttonStyle(.plain)
                FatSlider(value: value, theme: theme) { v in
                    if kind == .volume { vol.set(Float(v)) } else { bri.set(Float(v)) }
                }
                .frame(height: 22)
                Text("\(Int((value * 100).rounded()))%")
                    .font(.system(size: 13, weight: .semibold).monospacedDigit()).foregroundStyle(theme.secondary)
                    .frame(width: 44, alignment: .trailing)
            }
            Text(kind == .volume ? "Output volume" : "Display brightness")
                .font(.system(size: 11)).foregroundStyle(theme.tertiary)
        }
        .padding(.horizontal, 30)
        .frame(maxHeight: .infinity)
    }

    private func symbol(_ v: Double) -> String {
        if kind == .brightness { return v < 0.3 ? "sun.min" : "sun.max" }
        if vol.muted || v == 0 { return "speaker.slash.fill" }
        return v < 0.33 ? "speaker.wave.1.fill" : (v < 0.66 ? "speaker.wave.2.fill" : "speaker.wave.3.fill")
    }
}

struct FatSlider: View {
    let value: Double
    let theme: Theme
    let onChange: (Double) -> Void
    @State private var dragging = false

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(theme.card.opacity(1.6))
                Capsule().fill(theme.primary)
                    .frame(width: max(g.size.height, g.size.width * value))
            }
            .scaleEffect(y: dragging ? 1.12 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: dragging)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { v in
                    dragging = true
                    onChange(min(max(v.location.x / g.size.width, 0), 1))
                }
                .onEnded { _ in dragging = false })
        }
    }
}
