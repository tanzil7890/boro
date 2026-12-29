// MARK: feat/bots
// The notch's line to the bots: the server's small public API (list the bots, start a task, follow
// it, answer it, stop it) and the key that lets this Mac use it.
//
// The key is made on the server's own API keys page, inside the Bots window, after you confirm it
// is you. It is handed straight to Boro, kept in the Mac's Keychain, and only ever sent to the
// server it was made on.

import Foundation
import Observation

struct BotInfo: Codable, Identifiable, Equatable, Sendable {
    var id: String
    var name: String
    /// The Space the bot is in, to tell two bots of the same name apart.
    var space: String
    /// Where the server keeps the bot's picture (a path on the server), when it has one.
    var avatar: String?
}

/// News of a bot's turn, wherever it was started: it finished, failed, or the bot waits on you.
struct BotAlert: Equatable, Sendable {
    enum Kind: String, Sendable { case completion, failure, help, takeover }
    var kind: Kind
    var title: String
    var body: String
    var bot: String
    /// The bot cannot go on, or did not finish, until you look.
    var needsYou: Bool

    init?(_ o: [String: Any]) {
        guard let k = o["kind"] as? String, let kind = Kind(rawValue: k), let bot = o["bot_id"] as? String else { return nil }
        self.kind = kind
        self.bot = bot
        title = String((o["title"] as? String ?? "").prefix(120))
        body = String((o["body"] as? String ?? "").prefix(300))
        needsYou = o["needs_you"] as? Bool ?? false
    }
}

/// A task as the server reports it.
struct RemoteTask: Equatable, Sendable {
    enum Status: String, Sendable { case working, needsInput = "needs_input", completed, failed, cancelled }
    var id: String
    var bot: String
    var status: Status
    /// The bot's replies so far.
    var output: String
    /// What the bot asked, while it waits for an answer.
    var question: String?
    var error: String?

    init?(_ o: [String: Any]) {
        guard let id = o["id"] as? String, let s = o["status"] as? String, let status = Status(rawValue: s) else { return nil }
        self.id = id
        self.status = status
        bot = o["bot_id"] as? String ?? ""
        output = o["output"] as? String ?? ""
        question = (o["question"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        error = (o["error"] as? String).flatMap { $0.isEmpty ? nil : $0 }
    }
}

enum BotsError: Error, Equatable {
    /// This Mac holds no key for the server.
    case notLinked
    /// The server no longer accepts the key.
    case unauthorized
    /// Nothing answered at the server's address.
    case unreachable
    /// Too many requests; try again after this many seconds.
    case busy(Int)
    /// The server said no: its status and its own words.
    case refused(Int, String)

    /// What to tell the person, in plain words.
    var text: String {
        switch self {
        case .notLinked: return "The notch is not connected to your bots yet. Connect it in Settings › Bots."
        case .unauthorized: return "The server no longer accepts this Mac's key. Connect again in Settings › Bots."
        case .unreachable: return "Boro's server is not answering. Open the Bots window to start it."
        case .busy: return "Too many requests at once. Try again in a minute."
        case .refused(_, let why): return why.isEmpty ? "The server refused that." : why
        }
    }
}

enum BotsAPI {
    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 30
        c.httpCookieStorage = nil
        c.httpShouldSetCookies = false
        c.urlCache = nil
        c.waitsForConnectivity = false
        return URLSession(configuration: c)
    }()

    /// A stream stays open while the bot works; the server sends a line now and then to keep it so.
    private static let streams: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 120
        c.timeoutIntervalForResource = 6 * 3600
        c.httpCookieStorage = nil
        c.httpShouldSetCookies = false
        c.urlCache = nil
        return URLSession(configuration: c)
    }()

    private static func request(_ method: String, _ path: String, key: String, body: [String: Any]? = nil) -> URLRequest {
        var r = URLRequest(url: BotsConfig.url("/api/v1" + path))
        r.httpMethod = method
        r.cachePolicy = .reloadIgnoringLocalCacheData
        r.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            r.httpBody = try? JSONSerialization.data(withJSONObject: body)
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return r
    }

    private static func failure(_ http: HTTPURLResponse, _ data: Data) -> BotsError {
        switch http.statusCode {
        case 401: return .unauthorized
        case 429: return .busy(Int(http.value(forHTTPHeaderField: "Retry-After") ?? "") ?? 30)
        default:
            let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            let message = (o?["error"] as? [String: Any])?["message"] as? String ?? ""
            return .refused(http.statusCode, String(message.prefix(400)))
        }
    }

    private static func map(_ error: Error) -> BotsError {
        if let e = error as? BotsError { return e }
        return .unreachable
    }

    private static func json(_ method: String, _ path: String, key: String, body: [String: Any]? = nil) async throws -> [String: Any] {
        do {
            let (data, resp) = try await session.data(for: request(method, path, key: key, body: body))
            guard let http = resp as? HTTPURLResponse else { throw BotsError.unreachable }
            guard (200..<300).contains(http.statusCode) else { throw failure(http, data) }
            guard let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { throw BotsError.refused(http.statusCode, "The server's answer could not be read.") }
            return o
        } catch { throw map(error) }
    }

    private static func task(_ o: [String: Any]) throws -> RemoteTask {
        guard let t = RemoteTask(o) else { throw BotsError.refused(200, "The server's answer could not be read.") }
        return t
    }

    /// The bots this key's person can use.
    static func bots(key: String) async throws -> [BotInfo] {
        let o = try await json("GET", "/models", key: key)
        return ((o["data"] as? [[String: Any]]) ?? []).compactMap { b in
            guard let id = b["id"] as? String, let name = b["name"] as? String else { return nil }
            return BotInfo(id: id, name: name, space: b["owned_by"] as? String ?? "", avatar: b["avatar"] as? String)
        }
    }

    /// A bot's picture, or nil. Only a path of the server's own API is asked for, and only a small image is taken.
    static func avatar(_ path: String, key: String) async -> Data? {
        guard path.hasPrefix("/api/v1/"), !path.contains(".."), !path.hasPrefix("//") else { return nil }
        var r = URLRequest(url: BotsConfig.url(path))
        r.cachePolicy = .reloadIgnoringLocalCacheData
        r.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        guard let (data, resp) = try? await session.data(for: r), let http = resp as? HTTPURLResponse, http.statusCode == 200,
              (http.value(forHTTPHeaderField: "Content-Type") ?? "").hasPrefix("image/"), data.count <= 2_000_000 else { return nil }
        return data
    }

    /// What your bots did or need, for as long as it is listened to. The server sends a line now and then to keep it open.
    static func alerts(key: String) -> AsyncThrowingStream<BotAlert, Error> {
        AsyncThrowingStream { out in
            let work = Task {
                do {
                    var r = request("GET", "/alerts", key: key)
                    r.setValue("text/event-stream", forHTTPHeaderField: "Accept")
                    let (bytes, resp) = try await streams.bytes(for: r)
                    guard let http = resp as? HTTPURLResponse else { throw BotsError.unreachable }
                    guard http.statusCode == 200 else {
                        var body = Data()
                        for try await b in bytes { body.append(b); if body.count > 4096 { break } }
                        throw failure(http, body)
                    }
                    var name = ""
                    for try await line in bytes.lines {
                        if line.hasPrefix("event:") {
                            name = line.dropFirst(6).trimmingCharacters(in: .whitespaces)
                        } else if line.hasPrefix("data:") {
                            let o = (try? JSONSerialization.jsonObject(with: Data(line.dropFirst(5).utf8))) as? [String: Any] ?? [:]
                            if name == "error" {
                                let e = o["error"] as? [String: Any]
                                throw BotsError.refused(e?["status"] as? Int ?? 500, String((e?["message"] as? String ?? "").prefix(400)))
                            }
                            if name == "alert", let a = BotAlert(o) { out.yield(a) }
                            name = ""
                        }
                    }
                    out.finish()
                } catch {
                    out.finish(throwing: Task.isCancelled ? CancellationError() : map(error))
                }
            }
            out.onTermination = { _ in work.cancel() }
        }
    }

    /// Sends a message to a bot's chat and starts its turn.
    static func start(bot: String, input: String, key: String) async throws -> RemoteTask {
        try task(await json("POST", "/tasks", key: key, body: ["bot": bot, "input": input]))
    }

    static func read(_ id: String, key: String) async throws -> RemoteTask {
        try task(await json("GET", "/tasks/\(id)", key: key))
    }

    /// A follow-up: an answer to the bot's question, or the next thing once it has finished.
    /// The task it went to is returned; after a finished task that is a new one.
    static func send(_ id: String, input: String, key: String) async throws -> RemoteTask {
        try task(await json("POST", "/tasks/\(id)/messages", key: key, body: ["input": input]))
    }

    static func stop(_ id: String, key: String) async throws -> RemoteTask {
        try task(await json("POST", "/tasks/\(id)/stop", key: key))
    }

    /// The task each time it changes, until it finishes or needs an answer.
    static func events(_ id: String, key: String) -> AsyncThrowingStream<RemoteTask, Error> {
        AsyncThrowingStream { out in
            let work = Task {
                do {
                    var r = request("GET", "/tasks/\(id)/events", key: key)
                    r.setValue("text/event-stream", forHTTPHeaderField: "Accept")
                    let (bytes, resp) = try await streams.bytes(for: r)
                    guard let http = resp as? HTTPURLResponse else { throw BotsError.unreachable }
                    guard http.statusCode == 200 else {
                        var body = Data()
                        for try await b in bytes { body.append(b); if body.count > 4096 { break } }
                        throw failure(http, body)
                    }
                    // Each event is one "data:" line of JSON, named by the "event:" line before it.
                    var name = ""
                    for try await line in bytes.lines {
                        if line.hasPrefix("event:") {
                            name = line.dropFirst(6).trimmingCharacters(in: .whitespaces)
                        } else if line.hasPrefix("data:") {
                            let o = (try? JSONSerialization.jsonObject(with: Data(line.dropFirst(5).utf8))) as? [String: Any] ?? [:]
                            if name == "error" {
                                let e = o["error"] as? [String: Any]
                                throw BotsError.refused(e?["status"] as? Int ?? 500, String((e?["message"] as? String ?? "").prefix(400)))
                            }
                            if let t = RemoteTask(o) { out.yield(t) }
                            name = ""
                        }
                    }
                    out.finish()
                } catch {
                    out.finish(throwing: Task.isCancelled ? CancellationError() : map(error))
                }
            }
            out.onTermination = { _ in work.cancel() }
        }
    }
}

/// This Mac's link to the bots: whether it holds a key, and the bots the key can use.
@Observable @MainActor
final class BotsLink {
    static let shared = BotsLink()

    private static let account = "bots.apiKey"
    /// The server the key was made on. A key is never sent anywhere else.
    private static let originKey = "bots.keyServer"
    private static let cacheKey = "bots.list"
    /// Set when you disconnected the notch yourself: a sign-in does not connect it again unasked.
    static let noAutoLinkKey = "bots.noAutoLink"

    private(set) var linked = false
    private(set) var bots: [BotInfo] = []
    /// Why the bots could not be listed, in plain words.
    private(set) var problem: String?
    private(set) var loading = false
    @ObservationIgnored private var lastRefresh: Date?

    /// At launch: what is known without asking the Keychain or the network.
    func start() {
        linked = Env.defaults.string(forKey: Self.originKey) == BotsConfig.origin
        if linked, let d = Env.defaults.data(forKey: Self.cacheKey), let list = try? JSONDecoder().decode([BotInfo].self, from: d) { bots = list }
    }

    func bot(_ id: String?) -> BotInfo? { id.flatMap { id in bots.first { $0.id == id } } }

    /// The key for the server at the address in use now, or nil.
    func key() async -> String? {
        guard Env.defaults.string(forKey: Self.originKey) == BotsConfig.origin else { return nil }
        // A test instance never reads the Keychain; a test that restarts it hands the key over again this way.
        if Env.isolated, let k = ProcessInfo.processInfo.environment["BORO_TEST_BOTS_KEY"], !k.isEmpty { return k }
        return await KeyVault.get(Self.account)
    }

    /// Takes the key the API keys page handed over. False when it does not look like a key.
    @discardableResult
    func adopt(_ raw: String) async -> Bool {
        guard let k = KeyVault.clean(raw), await KeyVault.set(k, for: Self.account) else { return false }
        Env.defaults.set(BotsConfig.origin, forKey: Self.originKey)
        Env.defaults.removeObject(forKey: Self.noAutoLinkKey)
        linked = true
        problem = nil
        BotsFeed.shared.sync()
        await refresh(force: true)
        return true
    }

    /// Forgets the key on this Mac. The server keeps it until it is deleted on the API keys page.
    func unlink(byYou: Bool = false) {
        if byYou { Env.defaults.set(true, forKey: Self.noAutoLinkKey) }
        KeyVault.remove(Self.account)
        Env.defaults.removeObject(forKey: Self.originKey)
        Env.defaults.removeObject(forKey: Self.cacheKey)
        linked = false
        bots = []
        problem = nil
        lastRefresh = nil
        BotsFeed.shared.sync()
    }

    /// The server's address changed: the key belonged to the old one.
    func addressChanged() {
        if Env.defaults.string(forKey: Self.originKey) != BotsConfig.origin { unlink() }
    }

    func refresh(force: Bool = false) async {
        guard linked, !loading else { return }
        if !force, let last = lastRefresh, Date().timeIntervalSince(last) < 45 { return }
        guard let k = await key() else { unlink(); return }
        loading = true
        defer { loading = false }
        do {
            let list = try await BotsAPI.bots(key: k)
            bots = list
            problem = nil
            lastRefresh = Date()
            BotAvatars.shared.load(list)
            if let d = try? JSONEncoder().encode(list) { Env.defaults.set(d, forKey: Self.cacheKey) }
        } catch let e as BotsError {
            problem = e.text
            // The key was deleted on the server: nothing on this Mac can use it any more.
            if e == .unauthorized { unlink(); problem = e.text }
        } catch {
            problem = BotsError.unreachable.text
        }
    }
}
