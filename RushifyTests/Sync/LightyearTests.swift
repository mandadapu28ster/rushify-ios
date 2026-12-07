import XCTest
@testable import Rushify

final class LightyearModelTests: XCTestCase {
    private func dec<T: Decodable>(_ s: String) -> T { try! JSONDecoder().decode(T.self, from: Data(s.utf8)) }

    func testStatusDecodesIncludingManualSync() {
        let s: LightyearStatus = dec(#"{"connected":true,"status":"connected","last_error":null,"last_synced_at":"2026-12-06T21:00:00+00:00","holdings_count":5,"balance_rows":2,"client_id_url":"x","redirect_uri":"y","manual_sync":{"max_per_24h":3,"used_in_window":1,"remaining":2}}"#)
        XCTAssertTrue(s.connected); XCTAssertEqual(s.holdingsCount, 5); XCTAssertEqual(s.balanceRows, 2); XCTAssertEqual(s.manualSync, LightyearManualSync(maxPer24h: 3, usedInWindow: 1, remaining: 2))
        XCTAssertTrue(lightyearCanSync(s)); XCTAssertEqual(LightyearMessages.buttonTitle(remaining: lightyearRemaining(s)), "Sync Lightyear (2 of 3 left today)")
    }
    func testStatusIsTolerantOfMissingAndUnknownKeys() {
        let s: LightyearStatus = dec(#"{"something_new":1,"holdings_count":"4"}"#)
        XCTAssertFalse(s.connected); XCTAssertNil(s.status); XCTAssertNil(s.manualSync); XCTAssertEqual(s.holdingsCount, 4)
        XCTAssertFalse(lightyearCanSync(s)); XCTAssertEqual(LightyearMessages.statusLabel(s), "Not connected")
        let e: LightyearStatus = dec("{}"); XCTAssertEqual(e, LightyearStatus())
    }
    func testButtonDisabledAtZeroLeftOrWhenNotConnected() {
        let zero: LightyearStatus = dec(#"{"connected":true,"status":"connected","manual_sync":{"max_per_24h":3,"used_in_window":3,"remaining":0}}"#)
        XCTAssertFalse(lightyearCanSync(zero)); XCTAssertEqual(LightyearMessages.buttonTitle(remaining: lightyearRemaining(zero)), "Sync Lightyear (0 of 3 left today)")
        let re: LightyearStatus = dec(#"{"connected":true,"status":"needs_reconnect","manual_sync":{"remaining":3}}"#)
        XCTAssertFalse(lightyearCanSync(re)); XCTAssertEqual(LightyearMessages.statusLabel(re), "Needs reconnect")
        XCTAssertEqual(LightyearMessages.statusLabel(nil), "Not set")
    }
    func testSyncResultDecodesStatusPlusCounts() {
        let r: LightyearSyncResult = dec(#"{"connected":true,"status":"connected","holdings_count":3,"balance_rows":1,"manual_sync":{"max_per_24h":3,"used_in_window":2,"remaining":1},"sync":{"accounts":2,"holdings":3,"balances":1,"fills":9,"errors":["x failed"]}}"#)
        XCTAssertEqual(r.status.manualSync?.remaining, 1); XCTAssertEqual(r.sync?.accounts, 2); XCTAssertEqual(r.sync?.fills, 9); XCTAssertNil(r.sync?.dividends); XCTAssertEqual(r.sync?.errors, ["x failed"])
        XCTAssertEqual(LightyearMessages.synced(r.sync!), "Synced 2 accounts, 3 holdings and 1 balance.")
        let bare: LightyearSyncResult = dec(#"{"connected":true}"#); XCTAssertNil(bare.sync)
    }
}

@MainActor
final class LightyearViewModelTests: XCTestCase {
    var env: TestEnv!; var stubs: SyncStubs!
    override func setUp() async throws { env = TestEnv(); stubs = SyncStubs() }
    private let connected = #"{"connected":true,"status":"connected","holdings_count":3,"balance_rows":1,"manual_sync":{"max_per_24h":3,"used_in_window":1,"remaining":2}}"#

    private func loaded(_ body: String? = nil) async -> LightyearViewModel {
        stubs.ok("GET", "/api/lightyear/status", body ?? connected)
        let vm = LightyearViewModel(repo: env.repo); vm.load()
        await syncWait("lightyear status") { vm.state.data != nil }
        return vm
    }

    func testLoadOnlyReadsStatusNeverSyncs() async {
        _ = await loaded()
        XCTAssertEqual(stubs.count("GET", "/api/lightyear/status"), 1)
        for p in ["/api/lightyear/sync", "/api/lightyear/refresh-if-stale"] { XCTAssertEqual(stubs.count("POST", p), 0) }
    }
    func testSuccessfulSyncShowsCountsAndRefreshes() async {
        let vm = await loaded()
        stubs.ok("POST", "/api/lightyear/sync", #"{"connected":true,"status":"connected","manual_sync":{"max_per_24h":3,"used_in_window":2,"remaining":1},"sync":{"accounts":2,"holdings":3,"balances":1}}"#)
        stubs.ok("GET", "/api/lightyear/status", #"{"connected":true,"status":"connected","manual_sync":{"max_per_24h":3,"used_in_window":2,"remaining":1}}"#)
        var refreshed = false
        await vm.syncNow { refreshed = true }?.value
        XCTAssertFalse(vm.sync.failed); XCTAssertEqual(vm.sync.message, "Synced 2 accounts, 3 holdings and 1 balance."); XCTAssertTrue(refreshed)
        XCTAssertEqual(vm.state.data?.value.manualSync?.remaining, 1)
        XCTAssertEqual(stubs.requests("POST", "/api/lightyear/sync").first?.value(forHTTPHeaderField: "Authorization"), "Bearer jwt-token")
    }
    func testLimit429ShowsServerDetail() async {
        let vm = await loaded()
        stubs.ok("POST", "/api/lightyear/sync", #"{"detail":"Manual sync limit reached (3 per 24h)."}"#, status: 429)
        await vm.syncNow()?.value
        XCTAssertTrue(vm.sync.failed); XCTAssertEqual(vm.sync.message, "Daily manual sync limit reached. Manual sync limit reached (3 per 24h).")
    }
    func testConflict409Messages() async {
        let vm = await loaded()
        stubs.ok("POST", "/api/lightyear/sync", #"{"detail":"Lightyear sync already running"}"#, status: 409)
        await vm.syncNow()?.value
        XCTAssertTrue(vm.sync.failed); XCTAssertEqual(vm.sync.message, "Lightyear sync already running")
        stubs.ok("POST", "/api/lightyear/sync", #"{"detail":"Lightyear needs reconnect"}"#, status: 409)
        await vm.syncNow()?.value
        XCTAssertEqual(vm.sync.message, LightyearMessages.needsReconnect)
    }
    func testUpstream502() async {
        let vm = await loaded()
        stubs.ok("POST", "/api/lightyear/sync", #"{"detail":"Lightyear upstream error"}"#, status: 502)
        await vm.syncNow()?.value
        XCTAssertEqual(vm.sync.message, "Lightyear sync failed: Lightyear upstream error")
    }
    func testNoRequestWhenNotConnectedOrNoSyncsLeft() async {
        let zero = await loaded(#"{"connected":true,"status":"connected","manual_sync":{"max_per_24h":3,"used_in_window":3,"remaining":0}}"#)
        XCTAssertNil(zero.syncNow())
        let off = await loaded(#"{"connected":false,"status":null}"#)
        XCTAssertNil(off.syncNow()); XCTAssertEqual(stubs.count("POST", "/api/lightyear/sync"), 0)
    }
}
