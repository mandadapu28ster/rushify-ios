import Foundation

/// Refuses an HTTPS -> HTTP redirect so a secure connection can never be downgraded silently.
final class NoDowngradeDelegate: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        if task.originalRequest?.url?.scheme == "https", request.url?.scheme == "http" { completionHandler(nil) } else { completionHandler(request) }
    }
}

/// URLSession settings shared by the API and icon clients. Auth is Bearer-only: the server also sets an HttpOnly
/// `rushify_token` cookie on login (for the web app), and cookie-credential requests need CSRF headers. An ephemeral
/// session with no cookie storage never stores or sends it, so behaviour never depends on cookies.
enum HTTPConfig {
    static func cookieFree(_ base: URLSessionConfiguration = .ephemeral) -> URLSessionConfiguration {
        base.httpCookieStorage = nil
        base.httpShouldSetCookies = false
        base.httpCookieAcceptPolicy = .never
        return base
    }

    /// Drops cookies a previous build (default session) may have left in the shared jar, so none stays usable after sign-out.
    static func purgeSharedCookies() {
        let jar = HTTPCookieStorage.shared
        (jar.cookies ?? []).forEach { jar.deleteCookie($0) }
    }

    /// `Retry-After` as seconds (delta-seconds or HTTP date), clamped to 0...120.
    static func retryAfter(_ response: HTTPURLResponse, now: Date = Date()) -> TimeInterval? {
        guard let raw = response.value(forHTTPHeaderField: "Retry-After")?.trimmingCharacters(in: .whitespaces), !raw.isEmpty else { return nil }
        if let secs = Double(raw) { return min(max(secs, 0), 120) }
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "GMT")
        f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return f.date(from: raw).map { min(max($0.timeIntervalSince(now), 0), 120) }
    }
}

/// HTTP client for the Rushify server: base URL and bearer token come from the session; a 401 on a signed-in call ends the session.
final class ApiClient {
    let session: SessionManager
    private let urlSession: URLSession
    /// Overload (503) retries for reads: attempts after the first, longest wait, and the sleeper (injectable for tests).
    var maxOverloadRetries = 2
    var maxRetryWait: TimeInterval = 5
    var sleep: (TimeInterval) async throws -> Void = { try await Task.sleep(nanoseconds: UInt64($0 * 1_000_000_000)) }

    init(session: SessionManager, urlSession: URLSession? = nil) {
        self.session = session
        if let urlSession { self.urlSession = urlSession } else {
            let cfg = HTTPConfig.cookieFree()
            cfg.timeoutIntervalForRequest = 30
            cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
            cfg.urlCache = nil
            self.urlSession = URLSession(configuration: cfg, delegate: NoDowngradeDelegate(), delegateQueue: nil)
        }
    }

    /// `auth: false` sends no token and never ends the session on 401 (login, public endpoints).
    /// `bearer` sends an explicit token (used right after login, before it is stored). `baseURL` overrides the stored server.
    @discardableResult
    func send(_ method: String, _ path: String, query: [URLQueryItem] = [], body: Data? = nil,
              auth: Bool = true, bearer: String? = nil, baseURL: String? = nil) async throws -> Data {
        let state = session.current
        guard let base = baseURL ?? state.serverUrl, var comps = URLComponents(string: base) else { throw ApiError.network("No server configured") }
        comps.path = path.hasPrefix("/") ? path : "/" + path
        comps.queryItems = query.isEmpty ? nil : query
        guard let url = comps.url else { throw ApiError.invalid("Bad request address") }

        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 30
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body { req.httpBody = body; req.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        let token = bearer ?? (auth ? state.token : nil)
        if let token { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }

        req.httpShouldHandleCookies = false

        var attempt = 0
        while true {
            let data: Data, response: URLResponse
            do { (data, response) = try await urlSession.data(for: req) }
            catch is CancellationError { throw CancellationError() }
            catch let e as URLError where e.code == .cancelled { throw CancellationError() }
            catch { throw ApiError.network(Self.describe(error)) }

            guard let http = response as? HTTPURLResponse else { throw ApiError.network("Invalid response from server") }
            if (200..<300).contains(http.statusCode) { return data }
            let retryAfter = HTTPConfig.retryAfter(http)
            // 503 + Retry-After is the server's admission control / DB pool exhaustion: reads wait and retry a couple of times.
            if http.statusCode == 503, method == "GET", let wait = retryAfter, attempt < maxOverloadRetries {
                attempt += 1
                try await sleep(min(wait, maxRetryWait))
                continue
            }
            let signedIn = auth && bearer == nil && state.token != nil
            if http.statusCode == 401 && signedIn { session.expire() }
            throw ApiErrors.map(status: http.statusCode, body: data, hadAuth: auth && bearer == nil && (state.token != nil || state.expired),
                                path: path, retryAfter: retryAfter)
        }
    }

    func get<T: Decodable>(_ path: String, query: [URLQueryItem] = [], as type: T.Type = T.self) async throws -> T {
        try Self.decode(try await send("GET", path, query: query))
    }

    static func decode<T: Decodable>(_ data: Data, as type: T.Type = T.self) throws -> T {
        do { return try JSONDecoder().decode(T.self, from: data) } catch { throw ApiError.server(200, "Unexpected response from server") }
    }

    static func describe(_ error: Error) -> String {
        guard let e = error as? URLError else { return error.localizedDescription }
        switch e.code {
        case .notConnectedToInternet, .dataNotAllowed: return "No internet connection"
        case .timedOut: return "The server took too long to respond"
        case .cannotConnectToHost, .cannotFindHost, .networkConnectionLost: return "Could not connect to the server"
        case .appTransportSecurityRequiresSecureConnection: return "This address needs HTTPS"
        default: return e.localizedDescription
        }
    }
}
