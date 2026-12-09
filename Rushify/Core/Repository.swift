import Foundation

struct Cached<T> {
    var value: T
    var fetchedAt: Date
}

/// Cache-first data access. A response that looks empty never overwrites good saved data.
final class Repository {
    let api: ApiClient
    let session: SessionManager
    let events = DataEvents()
    private let cache: CacheStore
    private let clock: () -> Date

    init(api: ApiClient, session: SessionManager, cache: CacheStore, clock: @escaping () -> Date = Date.init) {
        self.api = api; self.session = session; self.cache = cache; self.clock = clock
    }

    private func key(_ name: String) -> String { "\(session.current.cacheScope)|\(name)" }

    func cached<T: Decodable>(_ name: String, as type: T.Type = T.self) async -> Cached<T>? {
        guard let e = await cache.get(key(name)), let v = try? JSONDecoder().decode(T.self, from: e.body) else { return nil }
        return Cached(value: v, fetchedAt: e.fetchedAt)
    }

    func refresh<T: Decodable>(_ name: String, path: String, query: [URLQueryItem] = [], as type: T.Type = T.self,
                               isEmpty: (T) -> Bool = { _ in false }) async throws -> Cached<T> {
        let data = try await api.send("GET", path, query: query)
        let fresh: T = try ApiClient.decode(data)
        if isEmpty(fresh), let old: Cached<T> = await cached(name) { return old }
        let now = clock()
        await cache.put(CacheEntry(key: key(name), body: data, fetchedAt: now))
        return Cached(value: fresh, fetchedAt: now)
    }

    /// Saves a response that did not come through `refresh` (a POST that only reads, like the property calculation).
    func remember(_ name: String, data: Data) async { await cache.put(CacheEntry(key: key(name), body: data, fetchedAt: clock())) }

    func wipeCache() async { await cache.clear() }
    /// Forgets one saved response (a value that was just changed elsewhere must not come back from the cache).
    func forget(_ name: String) async { await cache.remove(key(name)) }

    // MARK: Auth

    func health(baseURL: String) async throws -> Health {
        try ApiClient.decode(try await api.send("GET", "api/health", auth: false, baseURL: baseURL))
    }

    /// Password is sent once and never stored; only the returned token is kept (Keychain).
    /// `client: mobile` asks for a short-lived access token plus a rotating refresh token (kept in the Keychain).
    func login(username: String, password: String, deviceName: String = DeviceNaming.current()) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["username": username, "password": password, "client": "mobile",
                                                               "device_name": deviceName, "platform": "ios"])
        let token: TokenResponse = try ApiClient.decode(try await api.send("POST", "api/auth/login", body: body, auth: false))
        let me: Me = try ApiClient.decode(try await api.send("GET", "api/auth/me", auth: false, bearer: token.accessToken))
        session.saveLogin(tokens: token, me: me)
    }

    /// Sign out: the local session is cleared at once; the server is told best-effort so this device's refresh token dies there too.
    func signOut() async {
        let refresh = session.refreshToken(), server = session.current.serverUrl
        session.logout()
        guard let refresh, let server, let body = try? JSONSerialization.data(withJSONObject: ["refresh_token": refresh]) else { return }
        _ = try? await api.send("POST", "api/auth/logout", body: body, auth: false, baseURL: server)
    }

    func devices() async throws -> [SignedInDevice] {
        let list: SignedInDevices = try ApiClient.decode(try await api.send("GET", "api/auth/devices"))
        return list.devices
    }

    func revokeDevice(id: String) async throws {
        try await api.send("DELETE", "api/auth/devices/\(id)")
    }

    /// Re-reads the signed-in profile (role, feature flags). Failures keep what is stored, so being offline never hides a feature.
    func refreshProfile() async {
        guard let me: Me = try? ApiClient.decode(try await api.send("GET", "api/auth/me")) else { return }
        session.updateProfile(me)
    }

    /// Debug builds only: sign in with an existing token (used to test against a real account without typing a password).
    func signIn(withToken token: String) async throws {
        let me: Me = try ApiClient.decode(try await api.send("GET", "api/auth/me", auth: false, bearer: token))
        session.saveLogin(token: token, me: me)
    }

    // MARK: Data

    func dashboardCached() async -> Cached<Dashboard>? { await cached("dashboard") }
    func dashboard() async throws -> Cached<Dashboard> {
        try await refresh("dashboard", path: "api/portfolio/dashboard") { (d: Dashboard) in d.rows.isEmpty && d.netWorthTotalBase == nil }
    }
}
