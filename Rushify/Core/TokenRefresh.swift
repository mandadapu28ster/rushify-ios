import Foundation

/// Pure decisions for rotating refresh tokens. Nothing here touches the network, the Keychain or the clock.
enum AuthPolicy {
    /// Refresh when the access token is expired or expires within this many seconds.
    static let leeway: TimeInterval = 120
    /// The background task refreshes once the last refresh is older than this.
    static let backgroundInterval: TimeInterval = 7 * 24 * 3600
    /// Never ask the system to run the background task sooner than this after now.
    static let minimumBackgroundDelay: TimeInterval = 15 * 60
    /// Server codes (`detail.code` of a 401 from api/auth/refresh) that end the session.
    static let signOutCodes: Set<String> = ["invalid", "expired", "reused", "revoked", "inactive"]

    /// The leeway for a token that lives `lifetime` seconds: 120 s, but never more than a quarter of the lifetime, so a
    /// short-lived token (a server set to 1 minute) is not refreshed on every single request.
    static func leeway(forLifetime lifetime: TimeInterval?) -> TimeInterval {
        guard let l = lifetime, l > 0 else { return leeway }
        return min(leeway, l / 4)
    }

    /// Proactive refresh on launch / foreground / before a request. Old sessions (no refresh token) never refresh.
    static func needsRefresh(hasRefreshToken: Bool, accessExpiresAt: Date?, accessLifetime: TimeInterval? = nil, now: Date) -> Bool {
        guard hasRefreshToken else { return false }
        guard let exp = accessExpiresAt else { return true }      // expiry unknown: be safe and refresh
        return exp.timeIntervalSince(now) <= leeway(forLifetime: accessLifetime)
    }

    /// What a refresh answer means for the session.
    enum Verdict: Equatable {
        case signOut(code: String)
        case transient          // 429, 5xx, timeouts, no network, unreadable answers: keep the session and retry later
    }

    /// `status` nil means the request never got an answer (offline, timeout, DNS).
    static func verdict(status: Int?, body: Data) -> Verdict {
        guard status == 401 else { return .transient }
        let code = errorCode(body)
        // A 401 whose body has no known code is still the server rejecting this refresh token.
        return .signOut(code: code ?? "invalid")
    }

    /// `detail.code` of `{"detail": {"code": "...", "message": "..."}}`. An unknown code is treated like an unreadable body.
    static func errorCode(_ body: Data) -> String? {
        guard let obj = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any],
              let d = obj["detail"] as? [String: Any], let c = (d["code"] as? String)?.lowercased(), signOutCodes.contains(c) else { return nil }
        return c
    }

    /// Whether the BGAppRefreshTask should refresh now.
    static func backgroundRefreshDue(hasRefreshToken: Bool, lastRefreshAt: Date?, now: Date) -> Bool {
        guard hasRefreshToken else { return false }
        guard let last = lastRefreshAt else { return true }
        return now.timeIntervalSince(last) >= backgroundInterval
    }

    /// When to ask the system to run the next background refresh; nil when there is nothing to refresh (signed out or an old session).
    static func nextBackgroundRun(hasRefreshToken: Bool, lastRefreshAt: Date?, now: Date) -> Date? {
        guard hasRefreshToken else { return nil }
        let due = (lastRefreshAt ?? now).addingTimeInterval(backgroundInterval)
        return max(due, now.addingTimeInterval(minimumBackgroundDelay))
    }

    /// Device name sent at sign-in: the device name, else its model, trimmed and capped.
    static func deviceName(name: String?, model: String?) -> String {
        for c in [name, model] { let t = (c ?? "").trimmingCharacters(in: .whitespacesAndNewlines); if !t.isEmpty { return String(t.prefix(64)) } }
        return "iPhone"
    }
}

/// One answer from POST api/auth/refresh. `status` is nil when no HTTP answer arrived.
struct RefreshHTTPResult { var status: Int?; var data: Data }

/// How the refresh request is sent (fake in tests). It must send no Authorization header and must not end the session by itself.
protocol RefreshTransport: AnyObject {
    func postRefresh(refreshToken: String) async -> RefreshHTTPResult
}

/// Rotates the refresh token. Single-flight: concurrent callers await the one request in flight, so rotation never races itself.
final class TokenRefresher: @unchecked Sendable {
    enum Outcome: Equatable {
        case refreshed
        case signedOut(code: String)
        case transient
        case notApplicable      // no refresh token (old session) or signed out
    }

    private let session: SessionManager
    private let transport: RefreshTransport
    private let clock: () -> Date
    private let lock = NSLock()
    private var inflight: Task<Outcome, Never>?

    init(session: SessionManager, transport: RefreshTransport, clock: @escaping () -> Date = Date.init) {
        self.session = session; self.transport = transport; self.clock = clock
    }

    /// Refreshes when the access token is expired or about to be. Launch / foreground entry point.
    @discardableResult func refreshIfNeeded() async -> Outcome {
        let s = session.current
        guard AuthPolicy.needsRefresh(hasRefreshToken: s.hasRefreshToken, accessExpiresAt: s.accessExpiresAt, accessLifetime: s.accessLifetime, now: clock()) else { return .notApplicable }
        return await refresh()
    }

    /// After a 401 for `failedToken`: when someone already rotated past that token the retry just needs the new one.
    func refreshAfterRejection(of failedToken: String?) async -> Outcome {
        let s = session.current
        guard s.hasRefreshToken else { return .notApplicable }
        if let failedToken, let now = s.token, now != failedToken, inflightTask() == nil { return .refreshed }
        return await refresh()
    }

    /// Forces a refresh (used by the background task and by 401 handling).
    @discardableResult func refresh() async -> Outcome {
        let task: Task<Outcome, Never> = {
            lock.lock(); defer { lock.unlock() }
            if let t = inflight { return t }
            let t = Task { [self] in
                let r = await perform()
                clearInflight()
                return r
            }
            inflight = t
            return t
        }()
        return await task.value
    }

    private func clearInflight() { lock.lock(); inflight = nil; lock.unlock() }
    private func inflightTask() -> Task<Outcome, Never>? { lock.lock(); defer { lock.unlock() }; return inflight }

    private func perform() async -> Outcome {
        guard let refreshToken = session.refreshToken() else { return .notApplicable }
        let result = await transport.postRefresh(refreshToken: refreshToken)
        if let status = result.status, (200..<300).contains(status) {
            guard let tokens = try? JSONDecoder().decode(TokenResponse.self, from: result.data),
                  !tokens.accessToken.isEmpty, tokens.refreshToken != nil else { return .transient }
            return session.applyRefresh(tokens, now: clock()) ? .refreshed : .notApplicable
        }
        switch AuthPolicy.verdict(status: result.status, body: result.data) {
        case .signOut(let code):
            // Only end the session if nobody rotated it meanwhile (a newer refresh token means this answer is about a dead one).
            if session.refreshToken() != refreshToken { return .refreshed }
            session.expire()
            return .signedOut(code: code)
        case .transient: return .transient
        }
    }
}
