import Foundation

// MARK: feat/extras - one careful way to fetch something from the internet.
// Used by calendar links, analytics and revenue: HTTPS only, no cookies or cache kept on disk, a size limit,
// and (for requests that carry a key) redirects to another host are refused so the key can never travel there.

enum FetchError: LocalizedError, Equatable {
    case notHTTPS, tooBig, redirected, badAnswer, status(Int)
    var errorDescription: String? {
        switch self {
        case .notHTTPS: "Only https addresses are allowed"
        case .tooBig: "The answer is too big"
        case .redirected: "The server sent the request somewhere else, so it was stopped"
        case .badAnswer: "The answer could not be read"
        case .status(let s):
            switch s {
            case 401: "The key was not accepted (401)"
            case 403: "This key is not allowed to read this (403)"
            case 404: "Not found (404)"
            case 429: "Too many requests, try again later (429)"
            default: "The server answered \(s)"
            }
        }
    }
}

final class LimitedFetch: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let limit: Int
    private let sameHostOnly: Bool
    private let lock = NSLock()
    private var data = Data()
    private var response: HTTPURLResponse?
    private var refused: FetchError?
    private var continuation: CheckedContinuation<(Data, HTTPURLResponse), Error>?

    private init(limit: Int, sameHostOnly: Bool) {
        self.limit = limit
        self.sameHostOnly = sameHostOnly
    }

    /// https, or this Mac itself inside an isolated test instance (mock servers).
    static func allowed(_ url: URL?) -> Bool {
        guard let url, let host = url.host, !host.isEmpty else { return false }
        if url.scheme?.lowercased() == "https" { return true }
        return Env.isolated && url.scheme?.lowercased() == "http" && host == "127.0.0.1"
    }

    /// Returns the body and response of a 2xx answer, or throws.
    static func run(_ request: URLRequest, limit: Int = 2_000_000, sameHostOnly: Bool = true) async throws -> (Data, HTTPURLResponse) {
        guard allowed(request.url) else { throw FetchError.notHTTPS }
        let fetch = LimitedFetch(limit: limit, sameHostOnly: sameHostOnly)
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 60
        config.httpShouldSetCookies = false
        config.urlCache = nil
        let session = URLSession(configuration: config, delegate: fetch, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let task = session.dataTask(with: request)
        let (data, response) = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { c in
                fetch.lock.withLock { fetch.continuation = c }
                task.resume()
            }
        } onCancel: { task.cancel() }
        guard (200..<300).contains(response.statusCode) else { throw FetchError.status(response.statusCode) }
        return (data, response)
    }

    private func finish(_ result: Result<(Data, HTTPURLResponse), Error>) {
        let c = lock.withLock { () -> CheckedContinuation<(Data, HTTPURLResponse), Error>? in
            let c = continuation
            continuation = nil
            return c
        }
        c?.resume(with: result)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        let old = task.originalRequest?.url
        let sameHost = request.url?.host?.lowercased() == old?.host?.lowercased() && request.url?.port == old?.port
        guard Self.allowed(request.url), sameHost || !sameHostOnly else {
            lock.withLock { refused = .redirected }
            task.cancel()
            completionHandler(nil)
            return
        }
        completionHandler(request)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard let http = response as? HTTPURLResponse else { completionHandler(.cancel); return }
        if http.expectedContentLength > Int64(limit) {
            lock.withLock { refused = .tooBig }
            completionHandler(.cancel)
            return
        }
        lock.withLock { self.response = http }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive chunk: Data) {
        let over = lock.withLock { () -> Bool in
            data.append(chunk)
            if data.count > limit { refused = .tooBig; return true }
            return false
        }
        if over { dataTask.cancel() }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let (refused, response, data) = lock.withLock { (self.refused, self.response, self.data) }
        if let refused { finish(.failure(refused)); return }
        if let error { finish(.failure(error)); return }
        guard let response else { finish(.failure(FetchError.badAnswer)); return }
        finish(.success((data, response)))
    }
}
