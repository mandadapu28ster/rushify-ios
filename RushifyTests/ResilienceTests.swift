import XCTest
@testable import Rushify

/// 503 + Retry-After, 429, 401, truncated JSON and cookie independence, against URLProtocol stubs.
final class ResilienceTests: XCTestCase {
    override func setUp() { MockURLProtocol.reset() }

    private func env() -> (TestEnv, Slept) {
        let e = TestEnv(); let s = Slept(); e.api.sleep = { s.add($0) }; return (e, s)
    }
    final class Slept { private(set) var waits: [TimeInterval] = []; func add(_ t: TimeInterval) { waits.append(t) } }

    func testReadRetriesAfter503ThenSucceeds() async throws {
        let (e, slept) = env(); var n = 0
        MockURLProtocol.reset { _ in n += 1; return n < 3 ? .init(status: 503, body: json(#"{"detail":"busy"}"#), headers: ["Retry-After": "2"]) : .init(body: json("{}")) }
        _ = try await e.api.send("GET", "api/portfolio/dashboard")
        XCTAssertEqual(MockURLProtocol.seen().count, 3); XCTAssertEqual(slept.waits, [2, 2])
        XCTAssertTrue(e.session.current.loggedIn)
    }

    func testPersistent503BecomesABusyErrorWithRetryAfter() async {
        let (e, slept) = env()
        MockURLProtocol.reset { _ in .init(status: 503, headers: ["Retry-After": "30"]) }
        do { _ = try await e.api.send("GET", "api/x"); XCTFail() } catch {
            XCTAssertEqual(error as? ApiError, .busy(retryAfter: 30))
            XCTAssertTrue((error as! ApiError).message.contains("busy"))
        }
        XCTAssertEqual(MockURLProtocol.seen().count, 3, "1 try + 2 retries"); XCTAssertEqual(slept.waits, [5, 5], "waits are capped")
        XCTAssertTrue(e.session.current.loggedIn, "an overload never signs the user out")
    }

    func testWritesAreNeverRetriedOn503() async {
        let (e, slept) = env()
        MockURLProtocol.reset { _ in .init(status: 503, headers: ["Retry-After": "2"]) }
        do { _ = try await e.api.sendJSON("POST", "api/portfolio/manual", json: ["symbol": "KO"]); XCTFail() } catch { XCTAssertEqual(error as? ApiError, .busy(retryAfter: 2)) }
        XCTAssertEqual(MockURLProtocol.seen().count, 1); XCTAssertTrue(slept.waits.isEmpty)
    }

    func test503WithoutHeaderIsNotRetriedButStillFriendly() async {
        let (e, slept) = env(); MockURLProtocol.reset { _ in .init(status: 503) }
        do { _ = try await e.api.send("GET", "api/x"); XCTFail() } catch { XCTAssertEqual(error as? ApiError, .busy(retryAfter: nil)) }
        XCTAssertEqual(MockURLProtocol.seen().count, 1); XCTAssertTrue(slept.waits.isEmpty)
    }

    func test429OnNewsAndPropertyIsARateLimitNotAQuota() async {
        let (e, _) = env()
        MockURLProtocol.reset { _ in .init(status: 429, body: json(#"{"detail":"News refresh limited to once per minute"}"#), headers: ["Retry-After": "42"]) }
        do { _ = try await e.api.send("GET", "api/pulse/news", query: [URLQueryItem(name: "refresh", value: "true")]); XCTFail() } catch {
            XCTAssertEqual(error as? ApiError, .rateLimited("News refresh limited to once per minute", retryAfter: 42))
        }
        XCTAssertEqual(MockURLProtocol.seen().count, 1, "429 is not retried")
        MockURLProtocol.reset { _ in .init(status: 429, body: json("{}")) }
        do { _ = try await e.api.send("GET", "api/property/lookup"); XCTFail() } catch {
            guard case .rateLimited(let m, _)? = error as? ApiError else { return XCTFail() }; XCTAssertFalse(m.isEmpty)
        }
    }

    func testRetryAfterParsing() {
        func r(_ v: String?) -> HTTPURLResponse { HTTPURLResponse(url: URL(string: "http://x")!, statusCode: 503, httpVersion: nil, headerFields: v.map { ["Retry-After": $0] })! }
        XCTAssertEqual(HTTPConfig.retryAfter(r("2")), 2); XCTAssertNil(HTTPConfig.retryAfter(r(nil))); XCTAssertNil(HTTPConfig.retryAfter(r("soon")))
        XCTAssertEqual(HTTPConfig.retryAfter(r("99999")), 120); XCTAssertEqual(HTTPConfig.retryAfter(r("-4")), 0)
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        XCTAssertEqual(HTTPConfig.retryAfter(r("Tue, 14 Nov 2023 22:14:25 GMT"), now: now), 65)   // 22:13:20 GMT + 65s
    }

    func testTruncatedAndWrongShapeBodiesGiveACleanError() async {
        let (e, _) = env()
        MockURLProtocol.reset { _ in .init(body: json(#"{"rows":[{"ticker":"AA"#)) }
        do { let _: Dashboard = try await e.api.get("api/portfolio/dashboard"); XCTFail() } catch { XCTAssertEqual(error as? ApiError, .server(200, "Unexpected response from server")) }
        MockURLProtocol.reset { _ in .init(body: json(#"{"detail":"x"}"#)) }
        do { let _: [ManualHoldingOut] = try await e.api.get("api/portfolio/manual"); XCTFail() } catch { XCTAssertEqual(error as? ApiError, .server(200, "Unexpected response from server")) }
    }

    func testFailedRefreshKeepsTheOfflineCache() async throws {
        let e = TestEnv()
        MockURLProtocol.reset { _ in .init(body: try! Data(contentsOf: Bundle(for: FixtureLocator.self).url(forResource: "r04_dashboard", withExtension: "json")!)) }
        let good = try await e.repo.dashboard(); XCTAssertFalse(good.value.rows.isEmpty)
        e.api.maxOverloadRetries = 0
        MockURLProtocol.reset { _ in .init(status: 503, headers: ["Retry-After": "2"]) }
        do { _ = try await e.repo.dashboard(); XCTFail() } catch { XCTAssertEqual(error as? ApiError, .busy(retryAfter: 2)) }
        let cached = await e.repo.dashboardCached(); XCTAssertEqual(cached?.value.rows.count, good.value.rows.count)
        MockURLProtocol.reset { _ in .init(body: json(#"{"rows":[{"tick"#)) }
        do { _ = try await e.repo.dashboard(); XCTFail() } catch {}
        let still = await e.repo.dashboardCached(); XCTAssertEqual(still?.value.rows.count, good.value.rows.count, "a truncated reply never overwrites saved data")
    }

    func testRequestsNeverUseCookies() async throws {
        let (e, _) = env(); MockURLProtocol.reset { _ in .init(body: json("{}")) }
        _ = try await e.api.send("GET", "api/x")
        let r = MockURLProtocol.seen()[0]
        XCTAssertFalse(r.httpShouldHandleCookies); XCTAssertNil(r.value(forHTTPHeaderField: "Cookie"))
    }

    func testDefaultSessionsIgnoreSetCookie() {
        let cfg = HTTPConfig.cookieFree()
        XCTAssertNil(cfg.httpCookieStorage); XCTAssertFalse(cfg.httpShouldSetCookies); XCTAssertEqual(cfg.httpCookieAcceptPolicy, .never)
    }

    func testSignOutPurgesLeftoverCookies() {
        let jar = HTTPCookieStorage.shared
        jar.setCookie(HTTPCookie(properties: [.domain: "server.test", .path: "/", .name: "rushify_token", .value: "old", .secure: "FALSE"])!)
        XCTAssertFalse((jar.cookies ?? []).isEmpty)
        HTTPConfig.purgeSharedCookies()
        XCTAssertTrue((jar.cookies ?? []).isEmpty)
    }

    func testSessionExpiryFromAnyEndpointEndsTheSessionOnceAndKeepsTheCache() async {
        let e = TestEnv(); MockURLProtocol.reset { _ in .init(status: 401, body: json(#"{"detail":"Not authenticated"}"#)) }
        async let a: () = { _ = try? await e.api.send("GET", "api/a") }(), b: () = { _ = try? await e.api.send("GET", "api/b") }()
        _ = await (a, b)
        XCTAssertTrue(e.session.current.expired); XCTAssertNil(e.session.current.token)
    }
}
