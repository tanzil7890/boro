import AppKit
import SwiftUI

// MARK: feat/extras - the language of the app's own buttons, titles and labels.

/// Translates a title that the app itself wrote. Never pass text that belongs to the user.
/// Text("…") with a literal is translated by SwiftUI; this is for titles that come from a variable.
func L(_ s: String) -> String { Bundle.main.localizedString(forKey: s, value: nil, table: nil) }

/// The same for a word that needs its own translation in one place: "Clear" is a sky here and a button there.
func L(_ s: String, in place: String) -> String { Bundle.main.localizedString(forKey: "\(place).\(s)", value: s, table: nil) }

/// English unless the user picks another language here or in System Settings, General, Language & Region.
/// The choice is macOS's own per-app setting, so both places always agree. It takes effect at the next launch.
enum AppLanguage: String, CaseIterable, Identifiable {
    case en, de, es, fr, hi, pt = "pt-BR"
    static let key = "AppleLanguages"
    var id: String { rawValue }

    /// Each language in its own words, so it can be found by someone who does not read the current one.
    var title: String {
        switch self {
        case .en: return "English"
        case .de: return "Deutsch"
        case .es: return "Español"
        case .fr: return "Français"
        case .hi: return "हिन्दी"
        case .pt: return "Português (Brasil)"
        }
    }

    /// The best match for a list such as ["es-MX", "en-GB"]: the first language Boro has, else English.
    static func match(_ languages: [String]) -> AppLanguage {
        for l in languages {
            if let exact = AppLanguage(rawValue: l) { return exact }
            let base = l.split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map(String.init) ?? l
            if let found = allCases.first(where: { $0.rawValue.split(separator: "-").first.map(String.init) == base }) { return found }
        }
        return .en
    }

    private static func saved(_ d: UserDefaults, _ domain: String?) -> [String]? {
        guard let domain else { return nil }
        return d.persistentDomain(forName: domain)?[key] as? [String]
    }

    /// The language asked for: a saved choice, else English whatever the Mac's own language is.
    static var chosen: AppLanguage { saved(.standard, Bundle.main.bundleIdentifier).map(match) ?? .en }

    /// The language this launch is running in.
    private(set) nonisolated(unsafe) static var running: AppLanguage = .en

    /// How far a button's text may shrink to fit. English was laid out to fit, so there it never shrinks.
    static var tightText: CGFloat { running == .en ? 1 : 0.7 }

    /// Call once, before the first text is looked up. Without a saved choice it holds Boro in English:
    /// otherwise a Mac set to French would switch to French by itself after an update.
    static func applyAtLaunch() {
        let d = UserDefaults.standard
        var want = chosen
        if Env.isolated, let test = ProcessInfo.processInfo.environment["BORO_TEST_LANG"] { want = match([test]) }
        else if saved(d, Bundle.main.bundleIdentifier) != nil { running = want; return }   // macOS already applied it
        var args = d.volatileDomain(forName: UserDefaults.argumentDomain)
        if args[key] == nil || Env.isolated {
            args[key] = [want.rawValue]
            d.setVolatileDomain(args, forName: UserDefaults.argumentDomain)
        }
        running = want
    }

    static func choose(_ l: AppLanguage) {
        guard !Env.isolated else { return }
        if l == .en { UserDefaults.standard.removeObject(forKey: key) } else { UserDefaults.standard.set([l.rawValue], forKey: key) }
    }

    static var canRestart: Bool { Bundle.main.bundlePath.hasSuffix(".app") && !Env.isolated }

    /// Quits, and opens the same app again once this process is gone.
    @MainActor static func restart() {
        guard canRestart else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "while /bin/kill -0 \"$0\" 2>/dev/null; do /bin/sleep 0.2; done; /usr/bin/open \"$1\"", "\(ProcessInfo.processInfo.processIdentifier)", Bundle.main.bundlePath]
        do { try p.run() } catch { return }
        AppDelegate.quitByUser()
    }
}

struct LanguageSettingsSection: View {
    @State private var choice = AppLanguage.chosen

    var body: some View {
        Section("Language") {
            Picker("Language", selection: $choice) {
                ForEach(AppLanguage.allCases) { Text(verbatim: $0.title).tag($0) }
            }
            .onChange(of: choice) { _, l in AppLanguage.choose(l) }
            if choice != AppLanguage.running {
                HStack {
                    Text("Restart Boro to use the new language.").foregroundStyle(.secondary)
                    Spacer()
                    if AppLanguage.canRestart { Button("Restart Now") { AppLanguage.restart() } }
                }
            }
            if choice != .en || AppLanguage.running != .en {
                Text("Buttons, titles and labels are translated. Longer explanations stay in English for now.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
