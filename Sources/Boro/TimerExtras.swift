import AppKit
import SwiftUI
import Observation

// MARK: feat/extras - water reminder and Pomodoro sessions.

/// A quiet nudge to drink something. Off by default; one one-shot timer at a time.
@MainActor
final class WaterReminder {
    static let shared = WaterReminder()
    private var timer: Timer?

    func apply(minutes: Int) {
        timer?.invalidate(); timer = nil
        guard minutes > 0 else { return }
        let t = Timer(timeInterval: TimeInterval(minutes * 60), repeats: false) { _ in MainActor.assumeIsolated { WaterReminder.shared.fired() } }
        t.tolerance = 15
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func fired() {
        let minutes = AppSettings.shared.prefs.extras.waterMinutes
        guard minutes > 0 else { return }
        // Nobody at the Mac, or a meeting: skip this one.
        if BoroContext.shared.current != .meeting, CharacterEngine.secondsSinceInput() < 600 {
            BoroModel.shared.enqueue(Peek(symbol: "drop.fill", title: "Time for some water", tint: .cyan, duration: 4, prominent: true))
        }
        apply(minutes: minutes)
    }
}

/// What a Pomodoro round does next. Kept apart from the clock so it can be tested.
enum Pomodoro {
    static func clamp(_ sessions: Int) -> Int { min(max(sessions, 2), 8) }

    /// The phase after a finished one, and the session number it belongs to. nil = the round is over.
    static func next(after phase: FocusTimer.Phase, session: Int, of sessions: Int) -> (phase: FocusTimer.Phase, session: Int)? {
        switch phase {
        case .work: session >= clamp(sessions) ? (.longRest, session) : (.rest, session)
        case .rest: (.work, session + 1)
        default: nil
        }
    }
}

struct FocusSessionsSettingsSection: View {
    @Bindable private var settings = AppSettings.shared

    var body: some View {
        Section("Focus sessions and water") {
            Toggle("Pomodoro sessions with a long break at the end", isOn: $settings.prefs.extras.pomodoro)
            if settings.prefs.extras.pomodoro {
                Stepper("Sessions: \(Pomodoro.clamp(settings.prefs.extras.pomodoroSessions))", value: $settings.prefs.extras.pomodoroSessions, in: 2...8)
                Picker("Long break", selection: $settings.prefs.extras.pomodoroLongBreak) {
                    ForEach([10, 15, 20, 30], id: \.self) { Text("\($0) min").tag($0) }
                }
                Text("The Focus timer runs \(settings.prefs.timerMinutes)-minute sessions with short breaks. While this is on, it replaces the match style (halves and half-time).")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Picker("Water reminder", selection: $settings.prefs.extras.waterMinutes) {
                Text("Off").tag(0)
                ForEach([30, 45, 60, 90, 120], id: \.self) { Text("Every \($0) min").tag($0) }
            }
        }
    }
}
