import AppKit
import SwiftUI

// MARK: feat/extras - checks for the language picker and the translation tables.

extension ExtrasDebug {
    static func languageChecks() {
        var c = Checks()
        c.equal("exact match", AppLanguage.match(["fr"]), .fr)
        c.equal("regional match", AppLanguage.match(["es-MX", "en-GB"]), .es)
        c.equal("Portuguese of any kind", [AppLanguage.match(["pt-BR"]), AppLanguage.match(["pt-PT"]), AppLanguage.match(["pt"])], [.pt, .pt, .pt])
        c.equal("skips languages Boro does not have", AppLanguage.match(["ja-JP", "de-AT"]), .de)
        c.equal("falls back to English", [AppLanguage.match(["ja"]), AppLanguage.match([]), AppLanguage.match(["xx-YY"])], [.en, .en, .en])
        c.equal("never confuses codes that start alike", AppLanguage.match(["fil", "hil"]), .en)

        // What this run should show: English unless the test asked for another language.
        let want = ProcessInfo.processInfo.environment["BORO_TEST_LANG"].map { AppLanguage.match([$0]) } ?? .en
        c.equal("running language", AppLanguage.running, want)
        let table = Bundle.main.path(forResource: "Localizable", ofType: "strings", inDirectory: nil, forLocalization: want.rawValue)
            .flatMap { NSDictionary(contentsOfFile: $0) as? [String: String] } ?? [:]
        if want == .en {
            let titles = ToolsTab.allCases.map(\.title) + SettingsPage.allCases.map(\.title) + CardKind.allCases.map(\.title) + ShortcutKind.allCases.map(\.title)
            c.equal("English titles are untouched", titles.map(L), titles)
            c.equal("weather words are untouched", [L("Clear", in: "weather"), L("Fog", in: "weather")], ["Clear", "Fog"])
            c.equal("a title SwiftUI draws is untouched", textWidth(Text("Cancel")), textWidth(Text(verbatim: "Cancel")))
        } else {
            c.equal("table is in the app", table.count > 700, true)
            c.equal("a title from a variable", L("Cancel"), table["Cancel"] ?? "missing")
            c.equal("the sky and the button differ", L("Clear", in: "weather") == L("Clear"), false)
            c.equal("a title SwiftUI draws", textWidth(Text("Hide the boro")), textWidth(Text(verbatim: table["Hide the boro"] ?? "missing")))
            c.equal("a percent sign survives", textWidth(Text("Peek at 80% and 95%")), textWidth(Text(verbatim: table["Peek at 80% and 95%"] ?? "missing")))
            let missing = (ToolsTab.allCases.map(\.title) + SettingsPage.allCases.map(\.title) + CardKind.allCases.map(\.title) + ShortcutKind.allCases.map(\.title)
                + BoroSkin.allCases.map(\.title) + BoroStyle.allCases.map(\.title) + BoroDisplay.allCases.map(\.title) + GameStatsCorner.allCases.map(\.title)
                + HolidayRegion.allCases.map(\.title)).filter { table[$0] == nil }
            c.equal("titles without a translation", Set(missing), ["Claude", "Claude Code", "Touch Bar", "YouTube"])
        }
        c.report("extras-lang")
    }

    private static func textWidth(_ t: Text) -> CGFloat { NSHostingView(rootView: t.font(.system(size: 40))).fittingSize.width }
}
