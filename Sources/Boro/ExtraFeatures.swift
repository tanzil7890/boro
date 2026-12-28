import AppKit
import SwiftUI

// MARK: feat/extras - starts and stops the newer features. main.swift calls these three functions and nothing else.

@MainActor
enum ExtraFeatures {
    static func start() {
        let p = AppSettings.shared.prefs.extras
        MessageStore.shared.start()
        ScreenTime.shared.apply(on: p.screenTime)
        WaterReminder.shared.apply(minutes: p.waterMinutes)
        Greeter.shared.apply(on: p.greetings)
        AnalyticsStore.shared.start()
        GameMode.shared.apply()
    }

    static func prefsChanged(_ old: ExtraPrefs, _ new: ExtraPrefs) {
        guard old != new else { return }
        if old.holidayRegion != new.holidayRegion { MonthCalendarService.shared.reload() }
        if old.screenTime != new.screenTime { ScreenTime.shared.apply(on: new.screenTime) }
        if old.waterMinutes != new.waterMinutes { WaterReminder.shared.apply(minutes: new.waterMinutes) }
        if old.greetings != new.greetings { Greeter.shared.apply(on: new.greetings) }
        if old.pomodoro != new.pomodoro { FocusTimer.shared.reset() }
        if (old.gameMode, old.gameStats, old.gameStatsOnlyInGames, old.gameStatsCorner) != (new.gameMode, new.gameStats, new.gameStatsOnlyInGames, new.gameStatsCorner)
            || old.gameApps != new.gameApps { GameMode.shared.apply() }
        if old.calendarCountdown != new.calendarCountdown { CalendarService.shared.refresh() }
        // feat/first-install: a page whose switch went off while it was open gives way to Home.
        let m = BoroModel.shared
        if (old.systemTab && !new.systemTab && m.page == .system) || (old.mirror && !new.mirror && m.page == .mirror)
            || (old.prompter && !new.prompter && m.page == .prompter) {
            withAnimation(BoroModel.openSpring) { m.page = .widgets }
        }
    }

    static func terminate() {
        ScreenTime.shared.flush()
        PhoneDrop.shared.quit()
    }
}
