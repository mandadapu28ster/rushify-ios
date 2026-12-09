import XCTest
@testable import Rushify

private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

/// Scripted answers for POST api/auth/refresh; counts calls and records which token was presented.
final class FakeRefreshTransport: RefreshTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var script: [RefreshHTTPResult] = []
    private(set) var presented: [String] = []
    var delay: UInt64 = 0
    var count: Int { lock.lock(); defer { lock.unlock() }; return presented.count }
    func enqueue(_ r: RefreshHTTPResult...) { lock.lock(); script += r; lock.unlock() }
    func postRefresh(refreshToken: String) async -> RefreshHTTPResult {
        lock.lock(); presented.append(refreshToken); let r = script.isEmpty ? RefreshHTTPResult(status: 500, data: Data()) : script.removeFirst(); lock.unlock()
        if delay > 0 { try? await Task.sleep(nanoseconds: delay) }
        return r
    }
    static func ok(access: String, refresh: String, expiresIn: Int = 3600) -> RefreshHTTPResult {
        RefreshHTTPResult(status: 200, data: Data(#"{"access_token":"\#(access)","token_type":"bearer","expires_in":\#(expiresIn),"refresh_token":"\#(refresh)","refresh_expires_at":"2027-01-10T10:00:00Z","session_expires_at":"2027-11-30T10:00:00Z"}"#.utf8))
    }
    static func rejected(_ code: String?) -> RefreshHTTPResult {
        RefreshHTTPResult(status: 401, data: Data((code.map { #"{"detail":{"code":"\#($0)","message":"Session ended. Please sign in again."}}"# } ?? #"{"detail":"nope"}"#).utf8))
    }
    static func http(_ s: Int?) -> RefreshHTTPResult { RefreshHTTPResult(status: s, data: Data(#"{"detail":"x"}"#.utf8)) }
}

final class ClockBox: @unchecked Sendable {
    private let l = NSLock(); private var d: Date
    init(_ d: Date) { self.d = d }
    var now: Date { get { l.lock(); defer { l.unlock() }; return d } set { l.lock(); d = newValue; l.unlock() } }
}

/// A signed-in mobile session (access token valid for an hour) with a refresher on a fake transport and a controllable clock.
final class RefreshEnv: @unchecked Sendable {
    let prefs = MemoryKeyValueStore(), secrets = MemoryKeyValueStore()
    let session: SessionManager
    let transport = FakeRefreshTransport()
    let api: ApiClient
    let refresher: TokenRefresher
    private let clockBox: ClockBox
    var now: Date { get { clockBox.now } set { clockBox.now = newValue } }

    init(now: Date = t0, signedInWithRefresh: Bool = true) {
        clockBox = ClockBox(now)
        session = SessionManager(store: prefs, secrets: secrets)
        session.setServer("http://server.test:8040")
        let me = Me(id: 7, email: "u@example.com", username: "TestUser")
        if signedInWithRefresh {
            var t = TokenResponse(); t.accessToken = "acc-1"; t.expiresIn = 3600; t.refreshToken = "rfr_one"
            session.saveLogin(tokens: t, me: me, now: now)
        } else { session.saveLogin(token: "legacy-jwt", me: me) }
        let cfg = URLSessionConfiguration.ephemeral; cfg.protocolClasses = [MockURLProtocol.self]
        api = ApiClient(session: session, urlSession: URLSession(configuration: cfg))
        let box = clockBox
        refresher = TokenRefresher(session: session, transport: transport, clock: { box.now })
        api.refresher = refresher
        api.maxOverloadRetries = 0
    }
}

final class AuthPolicyTests: XCTestCase {
    func testProactiveRefreshThreshold() {
        func need(_ secondsLeft: TimeInterval?, refresh: Bool = true) -> Bool {
            AuthPolicy.needsRefresh(hasRefreshToken: refresh, accessExpiresAt: secondsLeft.map { t0.addingTimeInterval($0) }, now: t0)
        }
        XCTAssertFalse(need(3600)); XCTAssertFalse(need(121))
        XCTAssertTrue(need(120)); XCTAssertTrue(need(30)); XCTAssertTrue(need(0)); XCTAssertTrue(need(-500))
        XCTAssertTrue(need(nil), "unknown expiry refreshes to be safe")
        XCTAssertFalse(need(-500, refresh: false), "an old session without a refresh token never refreshes")
    }

    func testShortLivedTokensUseAProportionalLeewayInsteadOfRefreshingEveryRequest() {
        func need(_ left: TimeInterval, life: TimeInterval?) -> Bool { AuthPolicy.needsRefresh(hasRefreshToken: true, accessExpiresAt: t0.addingTimeInterval(left), accessLifetime: life, now: t0) }
        XCTAssertEqual(AuthPolicy.leeway(forLifetime: 60), 15); XCTAssertEqual(AuthPolicy.leeway(forLifetime: 3600), 120); XCTAssertEqual(AuthPolicy.leeway(forLifetime: nil), 120)
        XCTAssertFalse(need(59, life: 60), "a fresh 60 s token is not refreshed straight away")
        XCTAssertTrue(need(15, life: 60)); XCTAssertTrue(need(0, life: 60))
        XCTAssertTrue(need(100, life: nil), "unknown lifetime keeps the 120 s leeway")
    }

    func testOnlyTheFiveCodesSignTheUserOut() {
        for code in ["invalid", "expired", "reused", "revoked", "inactive"] {
            XCTAssertEqual(AuthPolicy.verdict(status: 401, body: FakeRefreshTransport.rejected(code).data), .signOut(code: code), code)
        }
        XCTAssertEqual(AuthPolicy.verdict(status: 401, body: FakeRefreshTransport.rejected(nil).data), .signOut(code: "invalid"), "an unreadable 401 is still a rejection")
        XCTAssertEqual(AuthPolicy.verdict(status: 401, body: FakeRefreshTransport.rejected("mystery").data), .signOut(code: "invalid"))
    }

    func testTransientFailuresNeverSignOut() {
        for s in [429, 500, 502, 503, 504, 400, 403, 404] { XCTAssertEqual(AuthPolicy.verdict(status: s, body: Data()), .transient, "\(s)") }
        XCTAssertEqual(AuthPolicy.verdict(status: nil, body: Data()), .transient, "offline / timeout")
    }

    func testBackgroundDecisionAndScheduling() {
        let day: TimeInterval = 86400
        XCTAssertFalse(AuthPolicy.backgroundRefreshDue(hasRefreshToken: true, lastRefreshAt: t0.addingTimeInterval(-6 * day), now: t0))
        XCTAssertTrue(AuthPolicy.backgroundRefreshDue(hasRefreshToken: true, lastRefreshAt: t0.addingTimeInterval(-7 * day), now: t0))
        XCTAssertTrue(AuthPolicy.backgroundRefreshDue(hasRefreshToken: true, lastRefreshAt: nil, now: t0))
        XCTAssertFalse(AuthPolicy.backgroundRefreshDue(hasRefreshToken: false, lastRefreshAt: nil, now: t0), "legacy and signed-out sessions are left alone")
        XCTAssertNil(AuthPolicy.nextBackgroundRun(hasRefreshToken: false, lastRefreshAt: t0, now: t0))
        XCTAssertEqual(AuthPolicy.nextBackgroundRun(hasRefreshToken: true, lastRefreshAt: t0, now: t0.addingTimeInterval(day)), t0.addingTimeInterval(7 * day))
        XCTAssertEqual(AuthPolicy.nextBackgroundRun(hasRefreshToken: true, lastRefreshAt: t0.addingTimeInterval(-30 * day), now: t0), t0.addingTimeInterval(15 * 60), "overdue: soonest allowed, never in the past")
    }

    func testDeviceNameFallsBackAndIsCapped() {
        XCTAssertEqual(AuthPolicy.deviceName(name: "  Sam's iPhone ", model: "iPhone"), "Sam's iPhone")
        XCTAssertEqual(AuthPolicy.deviceName(name: "", model: "iPhone"), "iPhone")
        XCTAssertEqual(AuthPolicy.deviceName(name: nil, model: nil), "iPhone")
        XCTAssertEqual(AuthPolicy.deviceName(name: String(repeating: "x", count: 100), model: nil).count, 64)
    }

    func testLoginResponseDecodesWithAndWithoutRefreshFields() throws {
        let t = try JSONDecoder().decode(TokenResponse.self, from: FakeRefreshTransport.ok(access: "a", refresh: "rfr_x").data)
        XCTAssertEqual(t.refreshToken, "rfr_x"); XCTAssertEqual(t.expiresIn, 3600); XCTAssertNotNil(t.refreshExpiresAt); XCTAssertNotNil(t.sessionExpiresAt)
        let old = try JSONDecoder().decode(TokenResponse.self, from: Data(#"{"access_token":"jwt","token_type":"bearer"}"#.utf8))
        XCTAssertNil(old.refreshToken); XCTAssertNil(old.expiresIn)
        XCTAssertNotNil(AuthDates.parse("2026-12-09T10:00:00.123456+00:00")); XCTAssertNotNil(AuthDates.parse("2026-12-09T10:00:00"))
    }
}

final class TokenNeverLoggedTests: XCTestCase {
    func testNoTokenAppearsInDescriptionsOrPreferences() throws {
        let e = RefreshEnv()
        let t = try JSONDecoder().decode(TokenResponse.self, from: FakeRefreshTransport.ok(access: "SECRET-ACCESS", refresh: "rfr_SECRETREFRESH").data)
        for text in ["\(t)", String(describing: t), String(reflecting: t), "\(e.session.current.hasRefreshToken)"] {
            XCTAssertFalse(text.contains("SECRET")); XCTAssertFalse(text.contains("rfr_"))
        }
        XCTAssertFalse(String(describing: e.session.current).contains("rfr_"), "the refresh token is not part of observable state")
        e.session.applyRefresh(t)
        XCTAssertFalse(String(describing: e.session.current).contains("rfr_SECRETREFRESH"))
        XCTAssertEqual(e.secrets.get("refresh_token"), "rfr_SECRETREFRESH", "stored in the secrets (Keychain) store")
        XCTAssertNil(e.prefs.get("refresh_token"), "never in the preferences store")
        for k in ["server", "token", "user_id", "username", "access_exp", "last_refresh", "refresh_exp", "session_exp"] { XCTAssertFalse((e.prefs.get(k) ?? "").contains("rfr_"), k) }
    }
}

final class TokenRefresherTests: XCTestCase {
    func testRotationIsPersistedAndSurvivesRelaunch() async {
        let e = RefreshEnv()
        e.transport.enqueue(FakeRefreshTransport.ok(access: "acc-2", refresh: "rfr_two"))
        let r = await e.refresher.refresh()
        XCTAssertEqual(r, .refreshed); XCTAssertEqual(e.transport.presented, ["rfr_one"])
        XCTAssertEqual(e.session.current.token, "acc-2"); XCTAssertEqual(e.session.refreshToken(), "rfr_two")
        XCTAssertEqual(e.session.current.accessExpiresAt, t0.addingTimeInterval(3600)); XCTAssertEqual(e.session.current.lastRefreshAt, t0)
        let relaunched = SessionManager(store: e.prefs, secrets: e.secrets)
        XCTAssertEqual(relaunched.current.token, "acc-2"); XCTAssertEqual(relaunched.refreshToken(), "rfr_two"); XCTAssertTrue(relaunched.current.loggedIn)
        e.transport.enqueue(FakeRefreshTransport.ok(access: "acc-3", refresh: "rfr_three"))
        _ = await e.refresher.refresh()
        XCTAssertEqual(e.transport.presented, ["rfr_one", "rfr_two"], "the next refresh presents the rotated token, never the old one")
    }

    func testRefreshIfNeededOnlyWhenTheAccessTokenIsExpiredOrAboutTo() async {
        let e = RefreshEnv()
        let idle = await e.refresher.refreshIfNeeded()
        XCTAssertEqual(idle, .notApplicable); XCTAssertEqual(e.transport.count, 0)
        e.now = t0.addingTimeInterval(3600 - 119)
        e.transport.enqueue(FakeRefreshTransport.ok(access: "acc-2", refresh: "rfr_two"))
        let due = await e.refresher.refreshIfNeeded()
        XCTAssertEqual(due, .refreshed); XCTAssertEqual(e.transport.count, 1)
    }

    func testConcurrentCallersShareOneRequest() async {
        let e = RefreshEnv(); e.transport.delay = 150_000_000
        e.transport.enqueue(FakeRefreshTransport.ok(access: "acc-2", refresh: "rfr_two"))
        let results = await withTaskGroup(of: TokenRefresher.Outcome.self) { g -> [TokenRefresher.Outcome] in
            for _ in 0..<8 { g.addTask { await e.refresher.refresh() } }
            return await g.reduce(into: []) { $0.append($1) }
        }
        XCTAssertEqual(e.transport.count, 1, "rotation never races itself"); XCTAssertEqual(results, Array(repeating: .refreshed, count: 8))
        XCTAssertEqual(e.session.refreshToken(), "rfr_two")
    }

    func testEachSignOutCodeEndsTheSession() async {
        for code in ["invalid", "expired", "reused", "revoked", "inactive"] {
            let e = RefreshEnv(); e.transport.enqueue(FakeRefreshTransport.rejected(code))
            let r = await e.refresher.refresh()
            XCTAssertEqual(r, .signedOut(code: code)); XCTAssertTrue(e.session.current.expired, code)
            XCTAssertNil(e.session.current.token); XCTAssertNil(e.session.refreshToken()); XCTAssertNil(e.secrets.get("refresh_token"), code)
        }
    }

    func testTransientFailuresKeepTheSessionAndTheTokens() async {
        for result in [FakeRefreshTransport.http(429), FakeRefreshTransport.http(500), FakeRefreshTransport.http(503), FakeRefreshTransport.http(nil), RefreshHTTPResult(status: 200, data: Data("not json".utf8))] {
            let e = RefreshEnv(); e.transport.enqueue(result)
            let r = await e.refresher.refresh()
            XCTAssertEqual(r, .transient, "\(String(describing: result.status))")
            XCTAssertFalse(e.session.current.expired); XCTAssertEqual(e.session.current.token, "acc-1"); XCTAssertEqual(e.session.refreshToken(), "rfr_one")
            e.transport.enqueue(FakeRefreshTransport.ok(access: "acc-2", refresh: "rfr_two"))
            let retry = await e.refresher.refresh(); XCTAssertEqual(retry, .refreshed, "and a later retry works")
        }
    }
}

final class LegacySessionMigrationTests: XCTestCase {
    func testASessionFromThePreviousAppVersionKeepsWorking() async {
        let prefs = MemoryKeyValueStore(), secrets = MemoryKeyValueStore()
        prefs.put("server", "http://server.test:8040"); prefs.put("user_id", "7"); prefs.put("username", "TestUser")
        secrets.put("token", "old-7-day-jwt")                          // exactly what the previous version stored
        let s = SessionManager(store: prefs, secrets: secrets)
        XCTAssertTrue(s.current.loggedIn); XCTAssertEqual(s.current.token, "old-7-day-jwt")
        XCTAssertFalse(s.current.hasRefreshToken); XCTAssertNil(s.refreshToken()); XCTAssertNil(s.current.accessExpiresAt)
        XCTAssertFalse(AuthPolicy.needsRefresh(hasRefreshToken: s.current.hasRefreshToken, accessExpiresAt: s.current.accessExpiresAt, now: t0))
        XCTAssertNil(AuthPolicy.nextBackgroundRun(hasRefreshToken: s.current.hasRefreshToken, lastRefreshAt: nil, now: t0))
        let t = FakeRefreshTransport()
        let r = TokenRefresher(session: s, transport: t)
        let a = await r.refreshIfNeeded(), b = await r.refreshAfterRejection(of: "old-7-day-jwt"), c = await r.refresh()
        XCTAssertEqual([a, b, c], [.notApplicable, .notApplicable, .notApplicable]); XCTAssertEqual(t.count, 0)
    }

    func testLegacyTokenThatTheServerRejectsShowsTheNormalSignIn() async {
        let e = RefreshEnv(signedInWithRefresh: false)
        MockURLProtocol.reset { _ in .init(status: 401, body: json(#"{"detail":"Not authenticated"}"#)) }
        do { _ = try await e.api.send("GET", "api/portfolio/dashboard"); XCTFail() } catch { XCTAssertEqual(error as? ApiError, .sessionExpired) }
        XCTAssertTrue(e.session.current.expired); XCTAssertNil(e.session.current.token); XCTAssertEqual(e.transport.count, 0, "no refresh attempt without a refresh token")
    }

    func testPasswordTokenSignInStillWorksAndClearsAnyOldRefreshToken() {
        let e = RefreshEnv()
        e.session.saveLogin(token: "debug-token", me: Me(id: 7, email: "u@example.com", username: "TestUser"))
        XCTAssertFalse(e.session.current.hasRefreshToken); XCTAssertNil(e.secrets.get("refresh_token"))
    }
}

final class ReactiveRefreshTests: XCTestCase {
    func testA401RefreshesOnceAndRetriesTheRequestOnce() async throws {
        let e = RefreshEnv(); e.transport.enqueue(FakeRefreshTransport.ok(access: "acc-2", refresh: "rfr_two"))
        MockURLProtocol.reset { r in r.value(forHTTPHeaderField: "Authorization") == "Bearer acc-2" ? .init(status: 200, body: json(#"{"ok":true}"#)) : .init(status: 401, body: json(#"{"detail":"expired"}"#)) }
        let data = try await e.api.send("GET", "api/portfolio/dashboard")
        XCTAssertEqual(String(decoding: data, as: UTF8.self), #"{"ok":true}"#)
        XCTAssertEqual(MockURLProtocol.seen().map { $0.value(forHTTPHeaderField: "Authorization") }, ["Bearer acc-1", "Bearer acc-2"])
        XCTAssertEqual(e.transport.count, 1); XCTAssertFalse(e.session.current.expired)
    }

    func testASecond401AfterARefreshEndsTheSessionWithoutLooping() async {
        let e = RefreshEnv(); e.transport.enqueue(FakeRefreshTransport.ok(access: "acc-2", refresh: "rfr_two"))
        MockURLProtocol.reset { _ in .init(status: 401, body: json(#"{"detail":"nope"}"#)) }
        do { _ = try await e.api.send("GET", "api/x"); XCTFail() } catch { XCTAssertEqual(error as? ApiError, .sessionExpired) }
        XCTAssertEqual(MockURLProtocol.seen().count, 2); XCTAssertEqual(e.transport.count, 1); XCTAssertTrue(e.session.current.expired)
    }

    func testConcurrent401sTriggerOneRefresh() async {
        let e = RefreshEnv(); e.transport.delay = 150_000_000
        e.transport.enqueue(FakeRefreshTransport.ok(access: "acc-2", refresh: "rfr_two"))
        MockURLProtocol.reset { r in r.value(forHTTPHeaderField: "Authorization") == "Bearer acc-2" ? .init(status: 200, body: json("{}")) : .init(status: 401, body: json(#"{"detail":"expired"}"#)) }
        let oks = await withTaskGroup(of: Bool.self) { g -> Int in
            for i in 0..<5 { g.addTask { (try? await e.api.send("GET", "api/r\(i)")) != nil } }
            return await g.reduce(0) { $0 + ($1 ? 1 : 0) }
        }
        XCTAssertEqual(oks, 5); XCTAssertEqual(e.transport.count, 1, "single flight"); XCTAssertEqual(e.session.refreshToken(), "rfr_two")
    }

    func testRefreshRejectedOnA401SignsOut() async {
        let e = RefreshEnv(); e.transport.enqueue(FakeRefreshTransport.rejected("reused"))
        MockURLProtocol.reset { _ in .init(status: 401, body: json(#"{"detail":"expired"}"#)) }
        do { _ = try await e.api.send("GET", "api/x"); XCTFail() } catch { XCTAssertEqual(error as? ApiError, .sessionExpired) }
        XCTAssertTrue(e.session.current.expired)
    }

    func testTransientRefreshFailureOnA401KeepsTheSession() async {
        for r in [FakeRefreshTransport.http(429), FakeRefreshTransport.http(503), FakeRefreshTransport.http(nil)] {
            let e = RefreshEnv(); e.transport.enqueue(r)
            MockURLProtocol.reset { _ in .init(status: 401, body: json(#"{"detail":"expired"}"#)) }
            do { _ = try await e.api.send("GET", "api/x"); XCTFail() }
            catch { if case .network = (error as? ApiError) ?? .sessionExpired {} else { XCTFail("\(error)") } }
            XCTAssertFalse(e.session.current.expired, "\(String(describing: r.status))"); XCTAssertEqual(e.session.refreshToken(), "rfr_one"); XCTAssertEqual(e.session.current.token, "acc-1")
        }
    }

    func testAnExpiredAccessTokenIsRenewedBeforeTheRequestIsSent() async throws {
        let e = RefreshEnv(); e.now = t0.addingTimeInterval(3600)
        e.transport.enqueue(FakeRefreshTransport.ok(access: "acc-2", refresh: "rfr_two"))
        MockURLProtocol.reset { _ in .init(status: 200, body: json("{}")) }
        _ = try await e.api.send("GET", "api/x")
        XCTAssertEqual(MockURLProtocol.seen().map { $0.value(forHTTPHeaderField: "Authorization") }, ["Bearer acc-2"], "one request, already with the new token")
        XCTAssertEqual(e.transport.count, 1)
    }

    func testAProactiveRefreshThatIsRejectedStopsTheRequest() async {
        let e = RefreshEnv(); e.now = t0.addingTimeInterval(4000); e.transport.enqueue(FakeRefreshTransport.rejected("revoked"))
        MockURLProtocol.reset { _ in .init(status: 200, body: json("{}")) }
        do { _ = try await e.api.send("GET", "api/x"); XCTFail() } catch { XCTAssertEqual(error as? ApiError, .sessionExpired) }
        XCTAssertEqual(MockURLProtocol.seen().count, 0); XCTAssertTrue(e.session.current.expired)
    }

    func testRefreshAndLoginCallsNeverTriggerTheGlobalSignOut() async {
        let e = RefreshEnv()
        MockURLProtocol.reset { _ in .init(status: 401, body: json(#"{"detail":{"code":"expired","message":"x"}}"#)) }
        let r = await e.api.postRefresh(refreshToken: "rfr_one")
        XCTAssertEqual(r.status, 401); XCTAssertFalse(e.session.current.expired, "postRefresh leaves the decision to the refresher")
        let req = MockURLProtocol.seen().last!
        XCTAssertNil(req.value(forHTTPHeaderField: "Authorization"), "no Authorization header on refresh")
        XCTAssertTrue(req.url!.path.hasSuffix("/api/auth/refresh"))
        XCTAssertTrue(String(decoding: req.httpBody ?? (req.httpBodyStream.map { s in s.open(); defer { s.close() }; var d = Data(); var b = [UInt8](repeating: 0, count: 512); while s.hasBytesAvailable { let n = s.read(&b, maxLength: 512); if n <= 0 { break }; d.append(b, count: n) }; return d } ?? Data()), as: UTF8.self).contains("rfr_one"))
    }
}

final class LoginSignOutDevicesTests: XCTestCase {
    private func body(_ r: URLRequest) -> [String: Any] {
        var data = r.httpBody ?? Data()
        if data.isEmpty, let s = r.httpBodyStream { s.open(); defer { s.close() }; var b = [UInt8](repeating: 0, count: 1024); while s.hasBytesAvailable { let n = s.read(&b, maxLength: 1024); if n <= 0 { break }; data.append(b, count: n) } }
        return ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any]) ?? [:]
    }

    func testLoginAsksForAMobileSessionAndStoresTheRotatingTokens() async throws {
        let env = TestEnv(signedIn: false)
        MockURLProtocol.reset { r in
            if r.url!.path.hasSuffix("/login") { return .init(body: FakeRefreshTransport.ok(access: "acc-1", refresh: "rfr_one").data) }
            return .init(body: fixture("me"))
        }
        try await env.repo.login(username: "TestUser", password: "pw", deviceName: "Sam's iPhone")
        let login = MockURLProtocol.seen().first { $0.url!.path.hasSuffix("/login") }!
        let b = body(login)
        XCTAssertEqual(b["client"] as? String, "mobile"); XCTAssertEqual(b["platform"] as? String, "ios"); XCTAssertEqual(b["device_name"] as? String, "Sam's iPhone")
        XCTAssertEqual(env.session.current.token, "acc-1"); XCTAssertEqual(env.session.refreshToken(), "rfr_one"); XCTAssertTrue(env.session.current.hasRefreshToken)
    }

    func testSignOutClearsLocallyAndTellsTheServerBestEffort() async {
        let env = TestEnv(signedIn: false)
        var t = TokenResponse(); t.accessToken = "a"; t.expiresIn = 3600; t.refreshToken = "rfr_bye"
        env.session.saveLogin(tokens: t, me: Me(id: 7, username: "TestUser"))
        MockURLProtocol.reset { _ in .init(status: 500, body: json("{}")) }       // the server call fails: local sign-out still completes
        await env.repo.signOut()
        XCTAssertNil(env.session.current.token); XCTAssertNil(env.session.refreshToken()); XCTAssertFalse(env.session.current.hasRefreshToken)
        let logout = MockURLProtocol.seen().last!
        XCTAssertTrue(logout.url!.path.hasSuffix("/api/auth/logout")); XCTAssertEqual(body(logout)["refresh_token"] as? String, "rfr_bye")
        XCTAssertNil(logout.value(forHTTPHeaderField: "Authorization"))
    }

    func testSignOutWithAnOldSessionJustClears() async {
        let env = TestEnv(); MockURLProtocol.reset()
        await env.repo.signOut()
        XCTAssertNil(env.session.current.token); XCTAssertTrue(MockURLProtocol.seen().isEmpty, "no refresh token, nothing to revoke")
    }

    func testDevicesDecodeSortAndRevoke() async throws {
        let list = try JSONDecoder().decode(SignedInDevices.self, from: Data(#"""
        {"devices":[{"id":"f2","device_name":"Pixel","platform":"android","signed_in_at":"2026-11-01T10:00:00Z","last_used_at":"2026-12-05T10:00:00Z","session_expires_at":"2027-10-01T10:00:00Z","current":false},
                    {"id":"f1","device_name":"","platform":"ios","signed_in_at":"2026-12-01T10:00:00Z","last_used_at":"2026-12-01T10:00:00Z","session_expires_at":null,"current":true},
                    {"id":"f3","device_name":"Old","platform":"ios","last_used_at":"2026-12-08T10:00:00Z"}]}
        """#.utf8)).devices
        XCTAssertEqual(list.count, 3); XCTAssertTrue(list[1].current); XCTAssertNil(list[1].sessionExpiresAt)
        XCTAssertEqual(DevicesText.sorted(list).map(\.id), ["f1", "f3", "f2"], "this device first, then most recently used")
        XCTAssertEqual(DevicesText.title(list[1]), "Unnamed device"); XCTAssertEqual(DevicesText.platformLabel("android"), "Android")
        XCTAssertEqual(DevicesText.confirmTitle(list[0]), "Sign out \"Pixel\"?"); XCTAssertEqual(DevicesText.confirmTitle(list[1]), "Sign out of this device?")
        let env = TestEnv(); MockURLProtocol.reset { _ in .init(body: json(#"{"ok":true}"#)) }
        try await env.repo.revokeDevice(id: "f2")
        let del = MockURLProtocol.seen().last!; XCTAssertEqual(del.httpMethod, "DELETE"); XCTAssertTrue(del.url!.path.hasSuffix("/api/auth/devices/f2"))
    }

    func testSessionEndDateShowsTheYearOnlyWhenItIsNotThisYear() {
        let utc = TimeZone(identifier: "UTC")!
        let now = Date(timeIntervalSince1970: 1_796_817_600)               // 2026-12-09 12:00 UTC
        let sameYear = Date(timeIntervalSince1970: 1_798_200_300)          // 2026-12-25 12:05 UTC
        let nextYear = Date(timeIntervalSince1970: 1_827_921_933)          // 2027-12-04 12:05:33 UTC
        XCTAssertEqual(DevicesText.endDate(sameYear, now: now, zone: utc), "25 Dec, 12:05")
        XCTAssertEqual(DevicesText.endDate(nextYear, now: now, zone: utc), "4 Dec 2027, 12:05")
        XCTAssertNil(DevicesText.endDate(nil, now: now, zone: utc))
        XCTAssertEqual(DevicesText.endDate(sameYear, now: nextYear, zone: utc), "25 Dec 2026, 12:05", "a past year keeps its year too")
    }

    @MainActor func testRevokingThisDeviceSignsOutButAnotherJustLeavesTheList() async {
        let env = TestEnv(); var signedOut = 0
        let vm = DevicesViewModel(repo: env.repo) { signedOut += 1 }
        MockURLProtocol.reset { r in
            if r.httpMethod == "DELETE" { return .init(body: json(#"{"ok":true}"#)) }
            return .init(body: json(#"{"devices":[{"id":"a","device_name":"A","platform":"ios","current":true},{"id":"b","device_name":"B","platform":"android","current":false}]}"#))
        }
        await vm.load(); XCTAssertEqual(vm.devices.map(\.id), ["a", "b"])
        await vm.revoke(vm.devices[1]); XCTAssertEqual(vm.devices.map(\.id), ["a"]); XCTAssertEqual(signedOut, 0)
        await vm.revoke(vm.devices[0]); XCTAssertEqual(signedOut, 1)
    }

    @MainActor func testRevokeOfADeviceAlreadyGoneExplainsAndLoadFailureIsShown() async {
        let env = TestEnv(); let vm = DevicesViewModel(repo: env.repo) {}
        MockURLProtocol.reset { _ in .init(status: 500, body: json(#"{"detail":"Boom"}"#)) }
        await vm.load(); XCTAssertEqual(vm.phase, .failed("Boom"))
        MockURLProtocol.reset { r in r.httpMethod == "DELETE" ? .init(status: 404, body: json(#"{"detail":"Device not found"}"#)) : .init(body: json(#"{"devices":[{"id":"b","device_name":"B","platform":"ios","current":false}]}"#)) }
        await vm.load(); await vm.revoke(vm.devices[0])
        XCTAssertTrue(vm.devices.isEmpty); XCTAssertEqual(vm.message, "That device was already signed out.")
    }
}

final class DeviceNamingTests: XCTestCase {
    func testKnownHardwareBecomesAReadableModelWithTheOsVersion() {
        XCTAssertEqual(DeviceNaming.display(machine: "iPhone17,1", systemVersion: "26.4.1"), "iPhone 16 Pro (iOS 26.4)")
        XCTAssertEqual(DeviceNaming.display(machine: "iPhone14,7", systemVersion: "17.0"), "iPhone 14 (iOS 17.0)")
    }
    func testUnknownHardwareFallsBackToTheFamilyNeverTheRawIdentifier() {
        XCTAssertEqual(DeviceNaming.display(machine: "iPhone99,9", systemVersion: "27.0"), "iPhone (iOS 27.0)")
        XCTAssertEqual(DeviceNaming.display(machine: "iPad14,3", systemVersion: "26.1"), "iPad (iOS 26.1)")
        XCTAssertEqual(DeviceNaming.display(machine: "arm64", systemVersion: "26.4"), "iPhone (iOS 26.4)")
        XCTAssertEqual(DeviceNaming.display(machine: nil, systemVersion: nil), "iPhone")
    }
    func testSimulatorUsesTheSimulatedDeviceName() {
        XCTAssertEqual(DeviceNaming.display(machine: "arm64", simulatorModel: "iPhone 17 Pro", systemVersion: "26.4.1"), "iPhone 17 Pro (iOS 26.4)")
    }
    func testVersionIsShortenedAndOddVersionsAreDropped() {
        XCTAssertEqual(DeviceNaming.shortVersion("26.4.1"), "26.4"); XCTAssertEqual(DeviceNaming.shortVersion("17"), "17")
        XCTAssertNil(DeviceNaming.shortVersion("")); XCTAssertNil(DeviceNaming.shortVersion("abc"))
        XCTAssertEqual(DeviceNaming.display(machine: "iPhone17,1", systemVersion: "beta"), "iPhone 16 Pro")
    }
    func testTheNameIsCappedAndTheCurrentDeviceHasOne() {
        XCTAssertLessThanOrEqual(DeviceNaming.display(machine: nil, simulatorModel: String(repeating: "x", count: 90), systemVersion: "26.4").count, 64)
        let n = DeviceNaming.current(); XCTAssertFalse(n.isEmpty); XCTAssertTrue(n.contains("(iOS "), n)
    }
}

final class LostRefreshResponseTests: XCTestCase {
    func testATimeoutKeepsTheOldRefreshTokenAndSessionAndALaterRetryReusesIt() async {
        let e = RefreshEnv()
        e.transport.enqueue(FakeRefreshTransport.http(nil))                       // the request timed out: the answer (if any) was lost
        let first = await e.refresher.refresh()
        XCTAssertEqual(first, .transient)
        XCTAssertEqual(e.session.refreshToken(), "rfr_one", "the stored refresh token is untouched")
        XCTAssertEqual(e.secrets.get("refresh_token"), "rfr_one"); XCTAssertFalse(e.session.current.expired); XCTAssertEqual(e.session.current.token, "acc-1")
        XCTAssertTrue(e.session.current.hasRefreshToken); XCTAssertTrue(e.session.current.loggedIn)
        e.transport.enqueue(FakeRefreshTransport.ok(access: "acc-2", refresh: "rfr_two"))
        let retry = await e.refresher.refresh()
        XCTAssertEqual(retry, .refreshed)
        XCTAssertEqual(e.transport.presented, ["rfr_one", "rfr_one"], "the retry presents the same old token (the server accepts a replay of it)")
        XCTAssertEqual(e.session.refreshToken(), "rfr_two")
    }
}
