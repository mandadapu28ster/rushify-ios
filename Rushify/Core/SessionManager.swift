import Foundation

struct SessionState: Equatable {
    var serverUrl: String?
    var token: String?
    var userId: Int?
    var username: String?
    var role: String?
    var baseCurrency = "GBP"
    var propertyBetaEnabled = false
    var expired = false
    /// Rotating-refresh sessions only. The refresh token itself is never part of this value (it lives in the Keychain),
    /// so printing or logging a state cannot leak it.
    var hasRefreshToken = false
    var accessExpiresAt: Date?
    var accessLifetime: TimeInterval?
    var lastRefreshAt: Date?
    var refreshExpiresAt: Date?
    var sessionExpiresAt: Date?

    var isAdmin: Bool { role?.lowercased() == "admin" }
    var loggedIn: Bool { !(token ?? "").isEmpty && serverUrl != nil }
    var cleartext: Bool { serverUrl?.hasPrefix("http://") == true }
    /// Cache scope: server + user, so data never leaks across accounts or servers.
    var cacheScope: String { "\(serverUrl ?? "nil")|\(userId.map(String.init) ?? "nil")" }
}

/// Holds the server, the signed-in user and the token. Safe to call from any thread; `state` is what views observe.
final class SessionManager: ObservableObject, @unchecked Sendable {
    @Published private(set) var state: SessionState
    private var _current: SessionState
    private let lock = NSLock()
    private let store: KeyValueStore
    private let secrets: KeyValueStore

    init(store: KeyValueStore, secrets: KeyValueStore) {
        self.store = store; self.secrets = secrets
        let s = SessionState(
            serverUrl: store.get(K.server), token: secrets.get(K.token), userId: store.get(K.userId).flatMap(Int.init),
            username: store.get(K.username), role: store.get(K.role), baseCurrency: store.get(K.ccy) ?? "GBP", propertyBetaEnabled: store.get(K.propertyBeta) == "1")
        var st = s
        // A session saved by an older app version has only the access token: no refresh token, no expiries. It keeps working
        // until the server rejects it, then the normal sign-in shows.
        st.hasRefreshToken = !(secrets.get(K.refresh) ?? "").isEmpty && st.token != nil
        st.accessExpiresAt = store.get(K.accessExp).flatMap(Double.init).map(Date.init(timeIntervalSince1970:))
        st.accessLifetime = store.get(K.accessLife).flatMap(Double.init)
        st.lastRefreshAt = store.get(K.lastRefresh).flatMap(Double.init).map(Date.init(timeIntervalSince1970:))
        st.refreshExpiresAt = store.get(K.refreshExp).flatMap(Double.init).map(Date.init(timeIntervalSince1970:))
        st.sessionExpiresAt = store.get(K.sessionExp).flatMap(Double.init).map(Date.init(timeIntervalSince1970:))
        _current = st; state = st
    }

    var current: SessionState { lock.lock(); defer { lock.unlock() }; return _current }

    private func publish(_ s: SessionState) {
        _current = s
        if Thread.isMainThread { state = s } else { DispatchQueue.main.async { self.state = s } }
    }

    /// Changing the server drops the session. Returns true when the server actually changed.
    @discardableResult func setServer(_ url: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        if url == _current.serverUrl { return false }
        secrets.put(K.token, nil); clearAuthExtras()
        [K.userId, K.username, K.role, K.propertyBeta].forEach { store.put($0, nil) }
        store.put(K.server, url)
        publish(SessionState(serverUrl: url))
        return true
    }

    /// The refresh token, read from the Keychain only when needed (never cached in published state).
    func refreshToken() -> String? {
        lock.lock(); defer { lock.unlock() }
        guard _current.token != nil, let t = secrets.get(K.refresh), !t.isEmpty else { return nil }
        return t
    }

    private func clearAuthExtras() {
        secrets.put(K.refresh, nil)
        [K.accessExp, K.accessLife, K.lastRefresh, K.refreshExp, K.sessionExp].forEach { store.put($0, nil) }
    }

    private func storeTokens(_ t: TokenResponse, now: Date, into s: inout SessionState) {
        // The rotated refresh token is written first: if the process dies right after, the next launch has the live one.
        if let r = t.refreshToken { secrets.put(K.refresh, r) } else { secrets.put(K.refresh, nil) }
        secrets.put(K.token, t.accessToken)
        let accessExp = t.expiresIn.map { now.addingTimeInterval($0) }
        func put(_ k: String, _ d: Date?) { store.put(k, d.map { String($0.timeIntervalSince1970) }) }
        store.put(K.accessLife, t.expiresIn.map { String($0) }); s.accessLifetime = t.expiresIn
        put(K.accessExp, accessExp); put(K.refreshExp, t.refreshExpiresAt); put(K.sessionExp, t.sessionExpiresAt)
        put(K.lastRefresh, t.refreshToken == nil ? nil : now)
        s.token = t.accessToken; s.hasRefreshToken = t.refreshToken != nil
        s.accessExpiresAt = accessExp; s.refreshExpiresAt = t.refreshExpiresAt; s.sessionExpiresAt = t.sessionExpiresAt
        s.lastRefreshAt = t.refreshToken == nil ? nil : now
    }

    /// Sign-in with a login response (mobile: access + rotating refresh token).
    func saveLogin(tokens: TokenResponse, me: Me, now: Date = Date()) {
        lock.lock(); defer { lock.unlock() }
        var s = _current
        storeTokens(tokens, now: now, into: &s)
        store.put(K.userId, String(me.id)); store.put(K.username, me.username); store.put(K.ccy, me.baseCurrency); store.put(K.role, me.role)
        store.put(K.propertyBeta, me.propertyBetaEnabled ? "1" : nil)
        s.userId = me.id; s.username = me.username; s.role = me.role; s.baseCurrency = me.baseCurrency; s.expired = false
        s.propertyBetaEnabled = me.propertyBetaEnabled
        publish(s)
    }

    /// Stores a rotated token pair. The refresh token goes to the Keychain before anything else changes. Ignored when signed out.
    @discardableResult func applyRefresh(_ tokens: TokenResponse, now: Date = Date()) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard _current.token != nil, tokens.refreshToken != nil else { return false }
        var s = _current
        storeTokens(tokens, now: now, into: &s)
        publish(s)
        return true
    }

    func saveLogin(token: String, me: Me) {
        lock.lock(); defer { lock.unlock() }
        clearAuthExtras()
        secrets.put(K.token, token)
        store.put(K.userId, String(me.id)); store.put(K.username, me.username); store.put(K.ccy, me.baseCurrency); store.put(K.role, me.role)
        store.put(K.propertyBeta, me.propertyBetaEnabled ? "1" : nil)
        var s = _current
        s.token = token; s.userId = me.id; s.username = me.username; s.role = me.role; s.baseCurrency = me.baseCurrency; s.expired = false
        s.propertyBetaEnabled = me.propertyBetaEnabled
        s.hasRefreshToken = false; s.accessExpiresAt = nil; s.accessLifetime = nil; s.lastRefreshAt = nil; s.refreshExpiresAt = nil; s.sessionExpiresAt = nil
        publish(s)
    }

    /// Refreshes what the server says about the signed-in user (role, currency, feature flags) without touching the token.
    func updateProfile(_ me: Me) {
        lock.lock(); defer { lock.unlock() }
        guard _current.token != nil, _current.userId == me.id else { return }
        store.put(K.role, me.role); store.put(K.ccy, me.baseCurrency); store.put(K.propertyBeta, me.propertyBetaEnabled ? "1" : nil)
        var s = _current
        s.role = me.role; s.baseCurrency = me.baseCurrency; s.propertyBetaEnabled = me.propertyBetaEnabled
        if s != _current { publish(s) }
    }

    /// Single-flight: concurrent 401s clear the session once. Returns true for the caller that cleared it.
    @discardableResult func expire() -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard _current.token != nil else { return false }
        secrets.put(K.token, nil); clearAuthExtras()
        var s = _current; s.token = nil; s.expired = true; s.hasRefreshToken = false; s.accessExpiresAt = nil; s.accessLifetime = nil; s.lastRefreshAt = nil; s.refreshExpiresAt = nil; s.sessionExpiresAt = nil
        publish(s)
        return true
    }

    func logout() {
        lock.lock(); defer { lock.unlock() }
        secrets.put(K.token, nil); clearAuthExtras()
        [K.userId, K.username, K.role, K.propertyBeta].forEach { store.put($0, nil) }
        var s = _current; s.token = nil; s.userId = nil; s.username = nil; s.role = nil; s.propertyBetaEnabled = false; s.expired = false
        s.hasRefreshToken = false; s.accessExpiresAt = nil; s.accessLifetime = nil; s.lastRefreshAt = nil; s.refreshExpiresAt = nil; s.sessionExpiresAt = nil
        publish(s)
    }

    func clearServer() {
        lock.lock(); defer { lock.unlock() }
        secrets.put(K.token, nil); clearAuthExtras()
        [K.server, K.userId, K.username, K.role, K.propertyBeta].forEach { store.put($0, nil) }
        publish(SessionState())
    }

    func clearExpiredFlag() {
        lock.lock(); defer { lock.unlock() }
        var s = _current; s.expired = false; publish(s)
    }

    func cleartextAcknowledged(_ server: String) -> Bool { store.get(K.ack + server) == "1" }
    func acknowledgeCleartext(_ server: String) { store.put(K.ack + server, "1") }

    var hideBalances: Bool {
        get { store.get(K.hide) == "1" }
        set { store.put(K.hide, newValue ? "1" : "0") }
    }

    private enum K {
        static let server = "server", token = "token", userId = "user_id", username = "username", ccy = "ccy"
        static let propertyBeta = "property_beta", role = "role", ack = "ack:", hide = "hide"
        static let refresh = "refresh_token", accessExp = "access_exp", accessLife = "access_life", lastRefresh = "last_refresh", refreshExp = "refresh_exp", sessionExp = "session_exp"
    }
}
