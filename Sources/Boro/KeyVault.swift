import Foundation
import Security

// MARK: feat/extras - API keys (analytics and revenue) live in the macOS Keychain, on this Mac only:
// they are not in Boro's files, not in backups to other Macs and never in iCloud Keychain.

@MainActor
enum KeyVault {
    nonisolated private static let service = "app.boroformac.boro.keys"
    /// Read once per run. In an isolated test instance this is the only place a key is kept.
    private static var known: [String: String] = [:]

    static func get(_ account: String) async -> String? {
        if let k = known[account] { return k }
        guard !Env.isolated else { return nil }
        // Off the main thread: macOS may ask the user to unlock the Keychain.
        let k = await Task.detached { read(account) }.value
        if let k { known[account] = k }
        return k
    }

    @discardableResult
    static func set(_ value: String, for account: String) async -> Bool {
        if !Env.isolated {
            guard await Task.detached(operation: { write(value, account) }).value else { return false }
        }
        known[account] = value
        return true
    }

    static func remove(_ account: String) {
        known[account] = nil
        guard !Env.isolated else { return }
        Task.detached { _ = SecItemDelete(query(account) as CFDictionary) }
    }

    nonisolated private static func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account, kSecAttrSynchronizable as String: false]
    }

    nonisolated private static func read(_ account: String) -> String? {
        var q = query(account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    nonisolated private static func write(_ value: String, _ account: String) -> Bool {
        let data = Data(value.utf8)
        let changed = SecItemUpdate(query(account) as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        guard changed == errSecItemNotFound else { return changed == errSecSuccess }
        var q = query(account)
        q[kSecValueData as String] = data
        q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        q[kSecAttrLabel as String] = "Boro"
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }

    /// Keys never contain spaces or line breaks; copied text often does at the ends.
    nonisolated static func clean(_ s: String) -> String? {
        let k = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (8...512).contains(k.count), k.unicodeScalars.allSatisfy({ $0.value > 32 && $0.value < 127 }) else { return nil }
        return k
    }
}

/// Today, the last 7 days or the last 30 days, in the Mac's time zone.
enum StatRange: String, CaseIterable, Identifiable, Codable {
    case today, week, month
    var id: String { rawValue }
    var title: String { self == .today ? "Today" : (self == .week ? "7 days" : "30 days") }
    var days: Int { self == .today ? 1 : (self == .week ? 7 : 30) }

    func start(now: Date = Date(), _ cal: Calendar = .current) -> Date {
        cal.date(byAdding: .day, value: -(days - 1), to: cal.startOfDay(for: now)) ?? cal.startOfDay(for: now)
    }
    static func day(_ d: Date, _ cal: Calendar = .current) -> String { ScreenLog.key(d, cal) }
}

/// Where the tools send requests. Test instances send them to a mock server on this Mac instead.
enum StatHost {
    static func base(_ real: String) -> String {
        if Env.isolated { return ProcessInfo.processInfo.environment["BORO_TEST_API"] ?? "https://invalid.invalid" }
        return real
    }
}
