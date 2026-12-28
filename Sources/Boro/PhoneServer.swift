import Foundation
import Network
import Darwin

// MARK: feat/extras - a tiny web server for moving files between this Mac and a phone on the same Wi-Fi.
//
// It only exists while the user has it switched on. Safety, in short:
//  - it listens on one local address and answers local addresses only
//  - the link holds a random 128-bit key, and a 6-digit PIN shown on the Mac unlocks it (on by default);
//    five wrong PINs switch the server off, and every start makes a new link and a new PIN
//  - a phone can only download the files picked on the Mac (by random id, never by path)
//  - uploads get a cleaned-up name, never replace a file, and are marked as downloaded from elsewhere
//  - other web pages cannot use it (Host, Origin and custom-header checks, a strict cookie)
// The connection is plain HTTP, so it is not encrypted. The tool says so.

struct HTTPRequest: Equatable {
    var method = ""
    var segments: [String] = []           // percent-decoded path parts
    var query: [String: String] = [:]
    var headers: [String: String] = [:]   // lower-case names

    static let maxHead = 16_384

    /// Parses the head of a request (up to the empty line). Anything unusual is refused.
    static func parse(_ head: Data) -> HTTPRequest? {
        guard head.count <= maxHead, let text = String(data: head, encoding: .utf8) else { return nil }
        let lines = text.components(separatedBy: "\r\n")
        let first = (lines.first ?? "").split(separator: " ", omittingEmptySubsequences: false)
        guard first.count == 3, first[2] == "HTTP/1.1" || first[2] == "HTTP/1.0", ["GET", "HEAD", "POST", "PUT"].contains(first[0]), first[1].hasPrefix("/"),
              let parts = URLComponents(string: "http://x" + first[1]), parts.host == "x" else { return nil }
        var r = HTTPRequest()
        r.method = String(first[0])
        r.segments = parts.percentEncodedPath.split(separator: "/").map { $0.removingPercentEncoding ?? "" }
        for q in parts.queryItems ?? [] { r.query[q.name] = q.value ?? "" }
        for l in lines.dropFirst() where !l.isEmpty {
            guard let colon = l.firstIndex(of: ":"), let c = l.first, c != " ", c != "\t" else { return nil }
            let name = l[..<colon].lowercased()
            // Two lengths or two hosts would mean two readings of one request.
            if r.headers[name] != nil, ["content-length", "host", "transfer-encoding"].contains(name) { return nil }
            r.headers[name] = l[l.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        return r
    }

    /// "bytes=0-99", "bytes=100-", "bytes=-50" of a file. nil = no range asked; an empty range = cannot be met.
    static func range(_ header: String?, size: Int64) -> Range<Int64>? {
        guard let h = header, h.hasPrefix("bytes="), !h.contains(",") else { return nil }
        let p = h.dropFirst(6).split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        guard p.count == 2 else { return nil }
        if p[0].isEmpty {
            guard let last = Int64(p[1]), last > 0 else { return 0..<0 }
            return max(0, size - last)..<size
        }
        guard let a = Int64(p[0]), a >= 0, a < size else { return 0..<0 }
        guard let b = Int64(p[1]) else { return a..<size }
        return b >= a ? a..<min(size, b + 1) : 0..<0
    }

    var cookies: [String: String] {
        var out: [String: String] = [:]
        for c in (headers["cookie"] ?? "").split(separator: ";") {
            let kv = c.split(separator: "=", maxSplits: 1)
            if kv.count == 2 { out[kv[0].trimmingCharacters(in: .whitespaces)] = String(kv[1]) }
        }
        return out
    }
}

enum PhoneSafety {
    static func random(bytes: Int = 16) -> String {
        var b = [UInt8](repeating: 0, count: bytes)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes, &b) == errSecSuccess else { fatalError("no random numbers") }
        return b.map { String(format: "%02x", $0) }.joined()
    }
    static func pin() -> String { String(format: "%06d", Int.random(in: 0...999_999)) }

    /// Compares without giving away, through timing, how much was right.
    static func same(_ a: String, _ b: String) -> Bool {
        let x = Array(a.utf8), y = Array(b.utf8)
        var diff = UInt8(x.count == y.count ? 0 : 1)
        for i in 0..<max(x.count, y.count) { diff |= (i < x.count ? x[i] : 0) ^ (i < y.count ? y[i] : 0) }
        return diff == 0
    }

    /// A plain file name: no folders, no hidden files, no control characters, at most 200 bytes.
    static func fileName(_ raw: String) -> String {
        let last = raw.replacingOccurrences(of: "\\", with: "/").split(separator: "/").last.map(String.init) ?? ""
        var s = String(String.UnicodeScalarView(last.unicodeScalars.filter { $0.value >= 32 && $0.value != 127 && $0 != ":" && !(0x202A...0x202E).contains($0.value) && !(0x2066...0x2069).contains($0.value) }))
        s = s.trimmingCharacters(in: .whitespaces)
        while s.hasPrefix(".") { s.removeFirst() }
        s = s.trimmingCharacters(in: .whitespaces)
        let ext = String((s as NSString).pathExtension.prefix(20))
        var base = ext.isEmpty ? s : (s as NSString).deletingPathExtension
        while base.utf8.count > 200 - ext.utf8.count { base.removeLast() }
        guard !base.isEmpty else { return ext.isEmpty ? "File" : "File.\(ext)" }
        return ext.isEmpty ? base : "\(base).\(ext)"
    }

    /// Home and office networks, not the internet.
    static func isLocal(_ host: String) -> Bool {
        let h = host.split(separator: "%").first.map(String.init) ?? host
        var v4 = in_addr()
        if inet_pton(AF_INET, h, &v4) == 1 { return isLocal4(UInt32(bigEndian: v4.s_addr)) }
        var v6 = in6_addr()
        guard inet_pton(AF_INET6, h, &v6) == 1 else { return false }
        let b = withUnsafeBytes(of: &v6) { Array($0) }
        if b[0] == 0xFE && b[1] & 0xC0 == 0x80 { return true }              // fe80::/10
        if b[0] & 0xFE == 0xFC { return true }                              // fc00::/7
        if b[0..<10].allSatisfy({ $0 == 0 }), b[10] == 0xFF, b[11] == 0xFF { // an IPv4 address in IPv6 clothes
            return isLocal4(UInt32(b[12]) << 24 | UInt32(b[13]) << 16 | UInt32(b[14]) << 8 | UInt32(b[15]))
        }
        return b[0..<15].allSatisfy { $0 == 0 } && b[15] == 1
    }

    private static func isLocal4(_ a: UInt32) -> Bool {
        a >> 24 == 10 || a >> 20 == 0xAC1 || a >> 16 == 0xC0A8 || a >> 16 == 0xA9FE || a >> 24 == 127 || a >> 22 == 0x191   // 10/8, 172.16/12, 192.168/16, 169.254/16, 127/8, 100.64/10
    }

    /// This Mac's address on the local network (Wi-Fi or Ethernet), or nil.
    static func localAddress() -> String? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return nil }
        defer { freeifaddrs(list) }
        var found: [(String, String)] = []
        var p = list
        while let i = p {
            defer { p = i.pointee.ifa_next }
            let flags = Int32(i.pointee.ifa_flags)
            guard let a = i.pointee.ifa_addr, a.pointee.sa_family == UInt8(AF_INET), flags & IFF_UP != 0, flags & IFF_LOOPBACK == 0 else { continue }
            let name = String(cString: i.pointee.ifa_name)
            guard name.hasPrefix("en") || name.hasPrefix("bridge") else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(a, socklen_t(a.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let address = String(cString: host)
            if isLocal(address), !address.hasPrefix("169.254.") { found.append((name, address)) }
        }
        return found.sorted { $0.0.localizedStandardCompare($1.0) == .orderedAscending }.first?.1
    }
}

struct PhoneFile: Identifiable, Equatable, Sendable {
    let id: UUID
    let url: URL
    let name: String
    let size: Int64
}

final class PhoneServer: @unchecked Sendable {
    enum Event: Sendable {
        case ready(port: Int), failed(String), joined, wrongPIN(left: Int), locked
        case progress(name: String, done: Double), received(URL, Int64), text(String), activity
    }

    static let maxFile: Int64 = 20 * 1024 * 1024 * 1024
    static let maxChunk = 16 * 1024 * 1024
    static let maxConnections = 24
    static let maxText = 200_000
    static let pinTries = 5

    let token = PhoneSafety.random()
    let pin: String?
    private let address: String
    private let folder: URL
    private let event: @Sendable (Event) -> Void
    private let queue = DispatchQueue(label: "app.boroformac.phone")

    // Everything below is touched on `queue` only.
    private var listener: NWListener?
    private var port = 0
    private var connections: [ObjectIdentifier: NWConnection] = [:]
    private var sessions: Set<String> = []
    private var wrong = 0
    private var stopped = false
    private var files: [PhoneFile] = []
    private var uploads: [String: Upload] = [:]

    private final class Upload {
        let name: String, size: Int64, part: URL, handle: FileHandle
        var got: Int64 = 0
        var busy = false
        init(name: String, size: Int64, part: URL, handle: FileHandle) { self.name = name; self.size = size; self.part = part; self.handle = handle }
    }

    init(address: String, pin: String?, folder: URL, event: @escaping @Sendable (Event) -> Void) {
        self.address = address; self.pin = pin; self.folder = folder; self.event = event
    }

    func start() {
        queue.async { [self] in
            do {
                let p = NWParameters.tcp
                p.requiredLocalEndpoint = .hostPort(host: NWEndpoint.Host(address), port: .any)
                let l = try NWListener(using: p)
                listener = l
                l.stateUpdateHandler = { [weak self] s in
                    guard let self else { return }
                    switch s {
                    case .ready: self.port = Int(l.port?.rawValue ?? 0); self.event(.ready(port: self.port))
                    case .failed(let e): self.shutDown(); self.event(.failed(e.localizedDescription))
                    default: break
                    }
                }
                l.newConnectionHandler = { [weak self] c in self?.accept(c) }
                l.start(queue: queue)
            } catch { event(.failed(error.localizedDescription)) }
        }
    }

    func stop() { queue.async { self.shutDown() } }
    /// At quit: finished before the process ends, so no unfinished file is left behind.
    func stopNow() { queue.sync { self.shutDown() } }
    func share(_ list: [PhoneFile]) { queue.async { self.files = list } }

    private func shutDown() {
        guard !stopped else { return }
        stopped = true
        listener?.cancel(); listener = nil
        connections.values.forEach { $0.cancel() }
        connections = [:]
        sessions = []
        for u in uploads.values { try? u.handle.close(); try? FileManager.default.removeItem(at: u.part) }   // only our own unfinished .part files
        uploads = [:]
    }

    // MARK: Connections (one request each)

    private func accept(_ c: NWConnection) {
        guard !stopped, connections.count < Self.maxConnections, case .hostPort(let host, _) = c.endpoint, PhoneSafety.isLocal("\(host)") else { c.cancel(); return }
        let key = ObjectIdentifier(c)
        connections[key] = c
        c.stateUpdateHandler = { [weak self] s in
            switch s {
            case .failed, .cancelled: self?.connections[key] = nil
            default: break
            }
        }
        c.start(queue: queue)
        // Somebody who connects and says nothing is dropped.
        let patience = DispatchWorkItem { [weak c] in c?.cancel() }
        queue.asyncAfter(deadline: .now() + 15, execute: patience)
        readHead(c, Data(), patience)
    }

    private func readHead(_ c: NWConnection, _ soFar: Data, _ patience: DispatchWorkItem) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, done, error in
            guard let self, error == nil else { c.cancel(); return }
            var buffer = soFar
            if let data { buffer.append(data) }
            if let end = buffer.range(of: Data("\r\n\r\n".utf8)) {
                patience.cancel()
                guard let r = HTTPRequest.parse(buffer[buffer.startIndex..<end.lowerBound]) else { self.reply(c, 400); return }
                self.route(c, r, Data(buffer[end.upperBound...]))
            } else if buffer.count > HTTPRequest.maxHead || done { patience.cancel(); self.reply(c, 431) } else { self.readHead(c, buffer, patience) }
        }
    }

    // MARK: Requests

    private func route(_ c: NWConnection, _ r: HTTPRequest, _ early: Data) {
        // The address in the link, exactly: a web page elsewhere cannot point its own name at this server.
        guard r.headers["host"] == "\(address):\(port)" else { reply(c, 421); return }
        guard let given = r.segments.first, PhoneSafety.same(given, token) else { reply(c, 404); return }
        if let origin = r.headers["origin"], origin != "http://\(address):\(port)" { reply(c, 403); return }
        guard r.headers["transfer-encoding"] == nil else { reply(c, 501); return }
        let writes = r.method == "POST" || r.method == "PUT"
        // A custom header cannot be sent across sites without permission this server never gives.
        guard !writes || r.headers["x-boro"] == "1" else { reply(c, 403); return }
        let path = Array(r.segments.dropFirst())
        event(.activity)

        if r.method == "GET", path.isEmpty { sendPage(c); return }
        if r.method == "POST", path == ["pin"] {
            body(c, r, early, limit: 64) { [weak self] d in self?.checkPIN(c, String(decoding: d, as: UTF8.self)) }
            return
        }
        guard unlocked(r) else { json(c, 401, ["pin": pin != nil]); return }

        switch (r.method, path.count) {
        case ("GET", 1) where path[0] == "state":
            json(c, 200, ["files": files.map { ["id": $0.id.uuidString, "name": $0.name, "size": $0.size] as [String: Any] }])
        case ("GET", 2) where path[0] == "get", ("HEAD", 2) where path[0] == "get": download(c, r, path[1])
        case ("POST", 1) where path[0] == "new": newUpload(c, r)
        case ("GET", 2) where path[0] == "up":
            if let u = uploads[path[1]] { json(c, 200, ["received": u.got]) } else { reply(c, 404) }
        case ("PUT", 2) where path[0] == "up": chunk(c, r, path[1], early)
        case ("POST", 1) where path[0] == "text":
            body(c, r, early, limit: Self.maxText) { [weak self] d in
                guard let self else { return }
                let t = String(decoding: d, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                if !t.isEmpty { self.event(.text(t)) }
                self.json(c, 200, ["ok": true])
            }
        default: reply(c, 404)
        }
    }

    private func unlocked(_ r: HTTPRequest) -> Bool {
        if pin == nil { return true }   // the link alone is the key
        guard let s = r.cookies["boro"] else { return false }
        return sessions.contains { PhoneSafety.same($0, s) }
    }

    private func checkPIN(_ c: NWConnection, _ given: String) {
        guard let pin else { json(c, 200, ["ok": true]); return }
        guard PhoneSafety.same(given.trimmingCharacters(in: .whitespacesAndNewlines), pin) else {
            wrong += 1
            let left = Self.pinTries - wrong
            json(c, 403, ["left": max(0, left)])
            if left <= 0 {
                event(.locked)
                queue.asyncAfter(deadline: .now() + 0.5) { self.shutDown() }
            } else { event(.wrongPIN(left: left)) }
            return
        }
        wrong = 0
        let s = PhoneSafety.random()
        sessions.insert(s)
        event(.joined)
        json(c, 200, ["ok": true], extra: ["Set-Cookie: boro=\(s); Path=/\(token)/; HttpOnly; SameSite=Strict; Max-Age=7200"])
    }

    private func newUpload(_ c: NWConnection, _ r: HTTPRequest) {
        guard let size = r.query["size"].flatMap(Int64.init), size >= 0 else { reply(c, 400); return }
        guard size <= Self.maxFile, uploads.count < 8 else { reply(c, 413); return }
        let name = PhoneSafety.fileName(r.query["name"] ?? "")
        let fm = FileManager.default
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let free = (try? folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage ?? .max
        guard size + 500_000_000 < free else { reply(c, 507); return }
        let id = PhoneSafety.random()
        let part = folder.appendingPathComponent(".boro-\(id).part")
        guard fm.createFile(atPath: part.path, contents: nil, attributes: [.posixPermissions: 0o600]), let h = try? FileHandle(forWritingTo: part) else { reply(c, 507); return }
        let u = Upload(name: name, size: size, part: part, handle: h)
        uploads[id] = u
        if size == 0 { finish(id, u) }
        json(c, 200, ["id": id, "received": 0])
    }

    private func chunk(_ c: NWConnection, _ r: HTTPRequest, _ id: String, _ early: Data) {
        guard let u = uploads[id] else { reply(c, 404); return }
        guard let length = r.headers["content-length"].flatMap(Int.init), length > 0, length <= Self.maxChunk else { reply(c, 413); return }
        guard !u.busy, let offset = r.query["offset"].flatMap(Int64.init), offset == u.got, offset + Int64(length) <= u.size else {
            json(c, 409, ["received": u.got])
            return
        }
        u.busy = true
        var left = length
        func take(_ d: Data) -> Bool {
            let piece = d.prefix(left)
            guard !piece.isEmpty else { return true }
            do { try u.handle.write(contentsOf: piece) } catch { return false }
            left -= piece.count
            u.got += Int64(piece.count)
            return true
        }
        func next() {
            if left == 0 {
                u.busy = false
                event(.progress(name: u.name, done: Double(u.got) / Double(max(u.size, 1))))
                let complete = u.got == u.size
                if complete { finish(id, u) }
                json(c, 200, ["received": u.got, "done": complete])
                return
            }
            // A phone that goes quiet in the middle may come back and carry on from what arrived.
            let patience = DispatchWorkItem { [weak c] in c?.cancel() }
            queue.asyncAfter(deadline: .now() + 30, execute: patience)
            c.receive(minimumIncompleteLength: 1, maximumLength: 262_144) { data, _, done, error in
                patience.cancel()
                guard error == nil, let data, take(data) else { u.busy = false; c.cancel(); return }
                if done && left > 0 { u.busy = false; c.cancel(); return }
                next()
            }
        }
        guard take(early) else { u.busy = false; reply(c, 507); return }
        next()
    }

    private func finish(_ id: String, _ u: Upload) {
        uploads[id] = nil
        try? u.handle.close()
        guard var url = Self.moveIntoPlace(u.part, folder: folder, name: u.name) else {
            try? FileManager.default.removeItem(at: u.part)
            event(.failed("Could not save \(u.name)"))
            return
        }
        // Gatekeeper then treats it like any other download.
        var v = URLResourceValues()
        v.quarantineProperties = [kLSQuarantineAgentNameKey as String: "Boro", kLSQuarantineTypeKey as String: kLSQuarantineTypeOtherDownload as String]
        try? url.setResourceValues(v)
        event(.received(url, u.size))
    }

    /// Gives the finished file the first free name. RENAME_EXCL makes the check and the move one step, so nothing is ever replaced.
    static func moveIntoPlace(_ part: URL, folder: URL, name: String) -> URL? {
        let base = (name as NSString).deletingPathExtension, ext = (name as NSString).pathExtension
        for n in 1...9999 {
            let file = n == 1 ? name : (ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)")
            let to = folder.appendingPathComponent(file)
            if renamex_np(part.path, to.path, UInt32(RENAME_EXCL)) == 0 { return to }
            if errno != EEXIST { return nil }
        }
        return nil
    }

    private func download(_ c: NWConnection, _ r: HTTPRequest, _ id: String) {
        guard let f = files.first(where: { $0.id.uuidString == id }), let h = try? FileHandle(forReadingFrom: f.url),
              let size = (try? h.seekToEnd()).map({ Int64($0) }) else { reply(c, 404); return }
        let asked = HTTPRequest.range(r.headers["range"], size: size)
        if let a = asked, a.isEmpty { try? h.close(); reply(c, 416, extra: ["Content-Range: bytes */\(size)"]); return }
        let part = asked ?? 0..<size
        let plain = String(f.name.unicodeScalars.map { $0.isASCII && $0 != "\"" && $0 != "\\" && $0.value >= 32 ? Character($0) : "_" })
        let coded = f.name.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "file"
        var head = ["Content-Type: application/octet-stream", "Accept-Ranges: bytes", "Content-Length: \(part.count)",
                    "Content-Disposition: attachment; filename=\"\(plain)\"; filename*=UTF-8''\(coded)"]
        if asked != nil { head.append("Content-Range: bytes \(part.lowerBound)-\(part.upperBound - 1)/\(size)") }
        send(c, head: status(asked == nil ? 200 : 206, head), body: nil, close: r.method == "HEAD")
        guard r.method != "HEAD" else { try? h.close(); return }
        try? h.seek(toOffset: UInt64(part.lowerBound))
        var left = Int64(part.count)
        func next() {
            guard left > 0, let d = try? h.read(upToCount: Int(min(left, 262_144))), !d.isEmpty else {
                try? h.close()
                c.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in c.cancel() })
                return
            }
            left -= Int64(d.count)
            c.send(content: d, completion: .contentProcessed { [weak self] e in
                if e != nil { try? h.close(); c.cancel(); return }
                self?.event(.activity)
                next()
            })
        }
        next()
    }

    private func body(_ c: NWConnection, _ r: HTTPRequest, _ early: Data, limit: Int, _ use: @escaping (Data) -> Void) {
        guard let length = r.headers["content-length"].flatMap(Int.init), length >= 0, length <= limit else { reply(c, 413); return }
        let patience = DispatchWorkItem { [weak c] in c?.cancel() }
        queue.asyncAfter(deadline: .now() + 20, execute: patience)
        func more(_ d: Data) {
            if d.count >= length { patience.cancel(); use(d.prefix(length)); return }
            c.receive(minimumIncompleteLength: 1, maximumLength: length - d.count) { data, _, done, error in
                guard error == nil, let data, !data.isEmpty, !done || d.count + data.count >= length else { patience.cancel(); c.cancel(); return }
                more(d + data)
            }
        }
        more(early)
    }

    // MARK: Answers

    private static let names = [200: "OK", 206: "Partial Content", 400: "Bad Request", 401: "Unauthorized", 403: "Forbidden", 404: "Not Found", 409: "Conflict", 413: "Too Large",
                                416: "Range Not Satisfiable", 421: "Misdirected Request", 431: "Headers Too Large", 501: "Not Implemented", 507: "Insufficient Storage"]

    private func status(_ code: Int, _ headers: [String]) -> Data {
        let all = ["HTTP/1.1 \(code) \(Self.names[code] ?? "Error")"] + headers
            + ["Cache-Control: no-store", "X-Content-Type-Options: nosniff", "X-Frame-Options: DENY", "Referrer-Policy: no-referrer", "Cross-Origin-Resource-Policy: same-origin", "Connection: close"]
        return Data((all.joined(separator: "\r\n") + "\r\n\r\n").utf8)
    }

    private func send(_ c: NWConnection, head: Data, body: Data?, close: Bool = true) {
        let all = head + (body ?? Data())
        if close { c.send(content: all, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in c.cancel() }) }
        else { c.send(content: all, completion: .contentProcessed { e in if e != nil { c.cancel() } }) }
    }

    private func reply(_ c: NWConnection, _ code: Int, extra: [String] = []) {
        send(c, head: status(code, extra + ["Content-Length: 0"]), body: nil)
    }

    private func json(_ c: NWConnection, _ code: Int, _ object: [String: Any], extra: [String] = []) {
        let d = (try? JSONSerialization.data(withJSONObject: object)) ?? Data("{}".utf8)
        send(c, head: status(code, extra + ["Content-Type: application/json", "Content-Length: \(d.count)"]), body: d)
    }

    private func sendPage(_ c: NWConnection) {
        let nonce = PhoneSafety.random()
        let d = Data(PhonePage.html.replacingOccurrences(of: "NONCE", with: nonce).utf8)
        let policy = "default-src 'none'; script-src 'nonce-\(nonce)'; style-src 'nonce-\(nonce)'; connect-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'"
        send(c, head: status(200, ["Content-Type: text/html; charset=utf-8", "Content-Security-Policy: \(policy)", "Content-Length: \(d.count)"]), body: d)
    }
}

/// The page a phone sees. File names are only ever set as text, never as HTML.
enum PhonePage {
    static let html = """
    <!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Boro</title>
    <style nonce="NONCE">
    :root{color-scheme:light dark;--bg:#f4f4f6;--card:#fff;--text:#1a1a1c;--soft:#6b6b72;--line:#e2e2e7;--go:#1769e0}
    @media(prefers-color-scheme:dark){:root{--bg:#111113;--card:#1d1d20;--text:#f3f3f5;--soft:#a0a0a8;--line:#323237;--go:#4a95ff}}
    *{box-sizing:border-box}body{margin:0;background:var(--bg);color:var(--text);font:17px/1.45 -apple-system,system-ui,sans-serif}
    main{max-width:480px;margin:0 auto;padding:24px 16px 48px}h1{font-size:28px;margin:0 0 4px}h2{font-size:17px;margin:28px 0 8px}p{margin:0 0 14px;color:var(--soft)}
    section[hidden],p[hidden]{display:none}.card{background:var(--card);border:1px solid var(--line);border-radius:14px;overflow:hidden}.card:empty{display:none}#ups{margin-top:10px}#textmsg{margin-top:10px}
    button,.pick{display:block;width:100%;border:0;border-radius:12px;background:var(--go);color:#fff;font:600 17px/1.2 -apple-system,system-ui,sans-serif;padding:15px;text-align:center;cursor:pointer}
    button.quiet{background:none;color:var(--go);border:1px solid var(--line);margin-top:10px}button:disabled{opacity:.5}
    input[type=text],textarea{width:100%;border:1px solid var(--line);border-radius:12px;background:var(--card);color:var(--text);font:inherit;padding:13px}
    #pin{font-size:30px;letter-spacing:.35em;text-align:center;margin-bottom:12px}input[type=file]{position:absolute;opacity:0;width:1px;height:1px}
    .row{display:flex;gap:12px;align-items:center;padding:13px 14px;border-top:1px solid var(--line);color:inherit;text-decoration:none}.row:first-child{border-top:0}
    .name{flex:1;min-width:0;overflow-wrap:anywhere}.meta{color:var(--soft);font-size:14px;white-space:nowrap}.bar{height:4px;background:var(--line)}.bar i{display:block;height:100%;width:0;background:var(--go)}
    .bad{color:#c9342b}@media(prefers-color-scheme:dark){.bad{color:#ff7b72}}:focus-visible{outline:3px solid var(--go);outline-offset:2px}
    </style></head><body><main>
    <h1>Boro</h1><p>Move files between this phone and the Mac.</p>
    <section id="lock" hidden><p>Type the 6-digit PIN shown on the Mac.</p><input id="pin" type="text" inputmode="numeric" autocomplete="off" maxlength="6" aria-label="PIN"><button id="unlock">Unlock</button><p id="lockmsg" class="bad" role="alert"></p></section>
    <section id="main" hidden>
    <h2>To the Mac</h2><label class="pick" for="files">Choose photos or files</label><input id="files" type="file" multiple><div id="ups" class="card"></div>
    <h2>Text</h2><textarea id="text" rows="3" aria-label="Text for the Mac" placeholder="Text or a link"></textarea><button id="send" class="quiet">Send text</button><p id="textmsg" role="status"></p>
    <h2>From the Mac</h2><div id="list" class="card"></div><p id="none" hidden>Nothing yet. Add files on the Mac.</p><button id="again" class="quiet">Refresh</button>
    </section><p id="gone" class="bad" role="alert" hidden>The Mac is not answering. Check that Phone is still switched on in Boro.</p>
    </main><script nonce="NONCE">
    const $=i=>document.getElementById(i),base=location.pathname.replace(/\\/?$/,'/'),H={'X-Boro':'1'},CHUNK=4*1024*1024;
    if(!location.pathname.endsWith('/'))history.replaceState(null,'',base);
    const size=n=>{const u=['bytes','KB','MB','GB'];let i=0;while(n>=1000&&i<3){n/=1000;i++}return (i?n.toFixed(n<10?1:0):n)+' '+u[i]};
    const wait=ms=>new Promise(r=>setTimeout(r,ms));
    async function state(){let r;try{r=await fetch(base+'state')}catch(e){$('gone').hidden=false;return}$('gone').hidden=true;
    if(r.status==401){$('lock').hidden=false;$('main').hidden=true;$('pin').focus();return}if(!r.ok){$('gone').hidden=false;return}
    const s=await r.json();$('lock').hidden=true;$('main').hidden=false;$('list').replaceChildren(...s.files.map(f=>{const a=document.createElement('a');a.className='row';a.href=base+'get/'+encodeURIComponent(f.id);a.setAttribute('download','');
    const n=document.createElement('span');n.className='name';n.textContent=f.name;const m=document.createElement('span');m.className='meta';m.textContent=size(f.size);a.append(n,m);return a}));$('none').hidden=s.files.length>0}
    async function unlock(){const b=$('unlock');b.disabled=true;try{const r=await fetch(base+'pin',{method:'POST',headers:H,body:$('pin').value.trim()});if(r.ok){$('lockmsg').textContent='';await state()}
    else{const s=await r.json();$('lockmsg').textContent=s.left?'That PIN is not right. '+s.left+' tries left.':'Too many tries. Start again on the Mac.';$('pin').value=''}}catch(e){$('gone').hidden=false}b.disabled=false}
    $('unlock').onclick=unlock;$('pin').onkeydown=e=>{if(e.key=='Enter')unlock()};$('pin').oninput=()=>{if($('pin').value.trim().length==6)unlock()};$('again').onclick=state;
    async function upload(f){const row=document.createElement('div'),line=document.createElement('div'),n=document.createElement('span'),m=document.createElement('span'),bar=document.createElement('div'),fill=document.createElement('i');
    line.className='row';n.className='name';m.className='meta';bar.className='bar';n.textContent=f.name;m.textContent='Waiting';line.append(n,m);bar.append(fill);row.append(line,bar);$('ups').prepend(row);return async()=>{
    try{const r=await fetch(base+'new?name='+encodeURIComponent(f.name)+'&size='+f.size,{method:'POST',headers:H});if(!r.ok)throw r.status==507?'No room on the Mac':'Not accepted';const id=(await r.json()).id;let at=0,miss=0;
    while(at<f.size){try{const p=await fetch(base+'up/'+id+'?offset='+at,{method:'PUT',headers:H,body:f.slice(at,Math.min(at+CHUNK,f.size))});if(p.status==404)throw 'Stopped on the Mac';const s=await p.json();at=s.received;miss=0}
    catch(e){if(typeof e=='string')throw e;if(++miss>6)throw 'Connection lost';m.textContent='Trying again';await wait(700*miss);const q=await fetch(base+'up/'+id).catch(()=>null);if(q&&q.ok)at=(await q.json()).received;continue}
    fill.style.width=(100*at/f.size)+'%';m.textContent=Math.floor(100*at/f.size)+'%'}
    fill.style.width='100%';m.textContent='Done'}catch(e){m.textContent=typeof e=='string'?e:'Failed';m.className='meta bad'}}}
    $('files').onchange=async()=>{const l=[...$('files').files];$('files').value='';const jobs=[];for(const f of l)jobs.push(await upload(f));for(const j of jobs)await j()};
    $('send').onclick=async()=>{const t=$('text').value;if(!t.trim())return;try{const r=await fetch(base+'text',{method:'POST',headers:H,body:t});$('textmsg').textContent=r.ok?'Sent to the Mac.':'Could not send.';if(r.ok)$('text').value=''}catch(e){$('textmsg').textContent='Could not send.'}};
    state();
    </script></body></html>
    """
}
