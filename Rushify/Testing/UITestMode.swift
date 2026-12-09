import Foundation

/// UI-test mode (debug builds only). `RUSHIFY_UITEST` selects a scenario; the app then talks to canned responses
/// bundled in UITestFixtures instead of a server, so XCUITests are deterministic and never touch real data.
///   1          signed in (default)
///   signedout  fresh install: Connect screen, then Login against the canned server
///   expired    signed in, but every authenticated call answers 401 (session expiry)
///   locked     signed in with the app lock on, so the lock screen shows first
///   nobeta     signed in, Property (Beta) is off for the account (no Property row in More)
///   property_empty / property_three   signed in; no tracked home / the maximum of three
///   property_forbidden   signed in with the flag on, but every /property call answers 403
///   property_error / property_savefail / property_syncfail   one failing call each
///   property_linked   one home plus its Holdings line "PROP_home-1" (no opened date / opening amount), edits on either page reach the other
///   healthfail / signedout_healthfail   GET api/health answers 503 (server version unavailable), signed in / on the Login screen
///   devices_single / devices_empty / devices_error / devices_gone   Signed-in devices screen variants (see DeviceFixtureStore)
///   admin      signed in as an admin (admin notes on Home and More)
///   snaptrade_link / snaptrade_reconnect / lightyear_reconnect / ai_nokey   one broker or AI status variant each (see `variants`)
enum UITestMode {
    static var scenario: String? {
        #if DEBUG
        return ProcessInfo.processInfo.environment["RUSHIFY_UITEST"]
        #else
        return nil
        #endif
    }
    static var isActive: Bool { scenario != nil }

    /// Session, network and cache for the scenario, or nil outside UI-test mode.
    static func parts() -> (session: SessionManager, urlSession: URLSession, cache: CacheStore, lock: AppLock)? {
        #if DEBUG
        guard let scenario else { return nil }
        let session = SessionManager(store: MemoryKeyValueStore(), secrets: MemoryKeyValueStore())
        if scenario == "signedout_healthfail" { session.setServer("http://uitest.local:8040") }     // straight to Login, health down
        else if scenario != "signedout" {
            session.setServer("http://uitest.local:8040")
            session.saveLogin(token: "uitest-token", me: Me(id: 7, email: "user@example.com", username: "TestUser", role: scenario == "admin" ? "admin" : "user", propertyBetaEnabled: scenario != "nobeta"))
        }
        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [FixtureURLProtocol.self]
        let prefs = MemoryKeyValueStore()
        if scenario == "locked" { prefs.put("lock_enabled", "1") }       // starts on the lock screen
        let lock = AppLock(store: prefs, authenticator: UITestAuthenticator())
        return (session, URLSession(configuration: cfg), MemoryCacheStore(), lock)
        #else
        return nil
        #endif
    }
}

#if DEBUG
/// Stands in for Face ID in UI tests. In the `locked` scenario the first (automatic) attempt fails, so the lock screen stays up
/// with its message and the Unlock button; the next attempt succeeds. Everywhere else it succeeds.
final class UITestAuthenticator: DeviceAuthenticator {
    private var calls = 0
    var methodName: String? { "Face ID" }
    func authenticate(reason: String) async -> Bool {
        try? await Task.sleep(nanoseconds: 200_000_000)
        calls += 1
        return !(UITestMode.scenario == "locked" && calls == 1)
    }
}

/// Serves `UITestFixtures/<METHOD>_<path>.json` (slashes become underscores, numeric ids become `id`).
final class FixtureURLProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    static func fixtureName(method: String, path: String, query: String?) -> String {
        let parts = path.split(separator: "/").map { Int($0) != nil ? "id" : String($0) }
        var name = method + "_" + parts.joined(separator: "_")
        if query?.contains("equity_series_step=daily") == true { name += "_daily" }
        return name
    }

    /// Scenario-specific replacements for single fixtures, so a screen's other states can be reached without a second copy of every file.
    static let variants: [String: [String: String]] = [
        "snaptrade_link": ["GET_api_snaptrade_status": #"{"snaptrade_configured":true,"snaptrade_needs_broker_link":true,"snaptrade_active_connections_count":0,"snaptrade_connections_count":0}"#],
        "snaptrade_reconnect": ["GET_api_snaptrade_status": #"{"snaptrade_configured":true,"snaptrade_needs_reconnect":true,"snaptrade_active_connections_count":0,"snaptrade_connections_count":1,"snaptrade_disabled":[{"id":"c1","disabled":true,"broker_name":"Hargreaves Lansdown"}]}"#],
        "lightyear_reconnect": ["GET_api_lightyear_status": #"{"connected":true,"status":"needs_reconnect","last_error":null,"holdings_count":3,"balance_rows":2,"manual_sync":{"max_per_24h":3,"used_in_window":1,"remaining":2}}"#],
        "ai_nokey": ["GET_api_portfolio_credentials": #"{"gemini_configured":false,"openai_configured":false,"ai_provider":"gemini"}"#],
    ]

    static func fixtureData(_ name: String) -> Data? {
        if let scenario = UITestMode.scenario, let v = variants[scenario]?[name] { return Data(v.utf8) }
        let url = Bundle.main.url(forResource: name, withExtension: "json", subdirectory: "UITestFixtures") ?? Bundle.main.url(forResource: name, withExtension: "json")
        return url.flatMap { try? Data(contentsOf: $0) }
    }

    static func respond(method: String, path: String, query: String?, hasAuth: Bool, body: String) -> (status: Int, data: Data) {
        let publicPaths: Set<String> = ["/api/health", "/api/auth/login", "/api/auth/replace-password"]
        if UITestMode.scenario == "expired", hasAuth, !publicPaths.contains(path) { return (401, Data(#"{"detail":"Not authenticated"}"#.utf8)) }
        if path == "/api/health", UITestMode.scenario?.hasSuffix("healthfail") == true { return (503, Data(#"{"detail":"down"}"#.utf8)) }
        // The app must ask for a mobile session and send a readable device name ("iPhone 16 Pro (iOS 26.4)", not just "iPhone").
        if path == "/api/auth/login", !(body.contains("\"client\":\"mobile\"") && body.contains("(iOS ") && body.contains("\"platform\":\"ios\"")) {
            return (400, Data(#"{"detail":"Login request is missing the mobile client fields"}"#.utf8))
        }
        if path == "/api/auth/login", body.contains("wrong") { return (401, Data(#"{"detail":"Login failure try again."}"#.utf8)) }
        if path == "/api/auth/replace-password", body.contains("wrong") { return (401, Data(#"{"detail":"Incorrect password"}"#.utf8)) }
        if path.hasPrefix("/api/auth/devices"), let r = DeviceFixtureStore.shared.respond(method: method, path: path) { return r }
        if path == "/api/auth/logout" { return (200, Data(#"{"ok":true}"#.utf8)) }
        if path == "/api/portfolio/manual" || path.hasPrefix("/api/portfolio/manual/"), let r = PropertyFixtureStore.shared.respondManual(method: method, path: path, body: body) { return r }
        if path.hasPrefix("/api/property"), let r = PropertyFixtureStore.shared.respond(method: method, path: path, body: body) { return r }
        let name = fixtureName(method: method, path: path, query: query)
        if var data = fixtureData(name) {
            // The profile fixture has Property (Beta) on; the `nobeta` scenario turns it off.
            if name == "GET_api_auth_me", UITestMode.scenario == "nobeta" {
                data = Data(String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\"property_beta_enabled\":true", with: "\"property_beta_enabled\":false").utf8)
            }
            return (200, data)
        }
        switch method {
        case "GET": return (404, Data(#"{"detail":"No fixture for \#(name)"}"#.utf8))
        case "DELETE": return (204, Data())
        default: return (200, Data("{}".utf8))
        }
    }

    override func startLoading() {
        guard let url = request.url else { client?.urlProtocol(self, didFailWithError: URLError(.badURL)); return }
        var bodyText = ""
        if let b = request.httpBody { bodyText = String(decoding: b, as: UTF8.self) }
        else if let s = request.httpBodyStream {
            s.open(); defer { s.close() }
            var data = Data(); var buf = [UInt8](repeating: 0, count: 1024)
            while s.hasBytesAvailable { let n = s.read(&buf, maxLength: 1024); if n <= 0 { break }; data.append(buf, count: n) }
            bodyText = String(decoding: data, as: UTF8.self)
        }
        let r = Self.respond(method: request.httpMethod ?? "GET", path: url.path, query: url.query, hasAuth: request.value(forHTTPHeaderField: "Authorization") != nil, body: bodyText)
        let resp = HTTPURLResponse(url: url, statusCode: r.status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: r.data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
#endif
