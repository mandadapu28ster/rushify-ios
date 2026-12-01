import XCTest
@testable import Rushify

/// Real responses captured from the final (0.4) backend (perf_user_001), decoded with the app's own models.
/// The decoders are lenient (missing keys give defaults), so each test also checks that the values that matter were actually read.
final class Rushify04ContractTests: XCTestCase {
    private func raw(_ name: String) -> Any { try! JSONSerialization.jsonObject(with: f04(name)) }
    private func f04(_ name: String) -> Data {
        let b = Bundle(for: FixtureLocator.self)
        let url = b.url(forResource: "r04_" + name, withExtension: "json") ?? b.url(forResource: "r04_" + name, withExtension: "json", subdirectory: "Fixtures/rushify-0.4")!
        return try! Data(contentsOf: url)
    }
    private func dec<T: Decodable>(_ name: String, as t: T.Type = T.self) -> T { try! ApiClient.decode(f04(name)) }
    private func obj(_ name: String) -> [String: Any] { raw(name) as! [String: Any] }
    private func count(_ name: String, _ key: String) -> Int { (obj(name)[key] as? [Any])?.count ?? -1 }

    func testLoginAndMe() {
        let t: TokenResponse = dec("login"); XCTAssertEqual(t.tokenType, "bearer"); XCTAssertFalse(t.accessToken.isEmpty)
        let me: Me = dec("me"); XCTAssertEqual(me.username, "perf_user_001"); XCTAssertGreaterThan(me.id, 0); XCTAssertEqual(me.baseCurrency, "GBP")
        let h: Health = dec("health"); XCTAssertEqual(h.status, "ok"); XCTAssertFalse(h.app.isEmpty)
    }

    func testDashboard() {
        let d: Dashboard = dec("dashboard")
        XCTAssertEqual(d.rows.count, count("dashboard", "rows")); XCTAssertGreaterThan(d.rows.count, 0)
        XCTAssertNotNil(d.totalMarketValueBase); XCTAssertNotNil(d.netWorthTotalBase); XCTAssertNotNil(d.totalCostBase)
        XCTAssertEqual(d.sectorAllocation.count, count("dashboard", "sector_allocation"))
        XCTAssertEqual(d.netWorthBreakdown.count, count("dashboard", "net_worth_breakdown"))
        XCTAssertNil(d.portfolioXirrAnnual, "null XIRR stays nil"); XCTAssertNotNil(d.portfolioXirrNote); XCTAssertEqual(d.listedEodCloseAsOf, "2026-11-30")
        XCTAssertTrue(d.rows.allSatisfy { !$0.ticker.isEmpty && $0.currentPrice != nil && $0.quantity != nil })
        XCTAssertEqual(Decimal(string: "259912.5924196997000000000000"), d.totalMarketValueBase, "decimal strings are parsed exactly")
    }

    func testHoldingsRollupsAndWealth() {
        let r: HoldingsRollups = dec("rollups")
        XCTAssertEqual(r.lines.count, count("rollups", "lines")); XCTAssertGreaterThan(r.lines.count, 0)
        XCTAssertTrue(r.lines.allSatisfy { !($0.brokerTicker ?? "").isEmpty })
        XCTAssertNotNil(r.lines.first?.dividendPayoutBaseSum)
        let w: HoldingsWealthSeries = dec("wealth"); XCTAssertEqual(w.assets.count, count("wealth", "assets")); XCTAssertEqual(w.minSnapshotsForChart, 5)
    }

    func testManualHoldingsListAndPage() {
        let all: [ManualHoldingOut] = dec("manual"), page: [ManualHoldingOut] = dec("manual_paged")
        XCTAssertEqual(all.count, (raw("manual") as! [Any]).count); XCTAssertEqual(page.count, 5, "limit=5 is honoured")
        XCTAssertEqual(all.prefix(5).map(\.id), page.map(\.id), "offset 0 returns the same first lots")
        XCTAssertTrue(all.contains { $0.symbol != nil && $0.quantity != nil && $0.costBaseGbp != nil })
        XCTAssertTrue(all.allSatisfy { $0.id > 0 })
    }

    func testPerformance() {
        let g: PerformanceGrowth = dec("growth"); XCTAssertEqual(g.periods.count, count("growth", "periods")); XCTAssertFalse(g.periods.isEmpty)
        let gd: PerformanceGrowth = dec("growth_daily"); XCTAssertEqual(gd.equityDaily?.count, count("growth_daily", "equity_daily")); XCTAssertFalse((gd.equityDaily ?? []).isEmpty)
        for name in ["benchmarks", "benchmarks_week"] {
            let b: PerformanceBenchmarks = dec(name)
            XCTAssertEqual(b.series.count, count(name, "series"), name); XCTAssertFalse(b.series.isEmpty, name)
            XCTAssertNotNil(b.series.first?.portfolioIndex, name); XCTAssertNotNil(b.series.first?.ftse100Index, name)
        }
        let d: PerformanceDividends = dec("dividends"); XCTAssertEqual(d.series.count, count("dividends", "series")); XCTAssertFalse(d.series.isEmpty)
    }

    func testPulse() {
        let r: PulseRadar = dec("radar"); XCTAssertEqual(r.dimensions.count, count("radar", "dimensions")); XCTAssertFalse(r.dimensions.isEmpty)
        let n: PulseNews = dec("news"); XCTAssertTrue(n.groups.isEmpty, "cached-only server: no news groups")
        XCTAssertNotNil(obj("news")["message"], "server explains why the list is empty")
        let w: PulseWatchlists = dec("watchlists"); XCTAssertEqual(w.watchlists.count, count("watchlists", "watchlists")); XCTAssertFalse(w.watchlists.isEmpty)
        XCTAssertTrue(w.watchlists.contains { !$0.items.isEmpty })
        let hits: [SymbolHit] = dec("symbol_search"); XCTAssertEqual(hits.count, (raw("symbol_search") as! [Any]).count)
        let q: SymbolQuote = dec("symbol_quote"); XCTAssertNotNil(q.lastPrice)
    }

    func testCorporateAndConnectionsWhenNothingIsConfigured() {
        let c: [CorporateAction] = dec("corporate"); XCTAssertTrue(c.isEmpty)
        let m: CorporateTickerMaps = dec("ticker_maps"); XCTAssertTrue(m.attentionItems.isEmpty)
        let flags: ConnectionsCredentialFlags = dec("credentials")
        XCTAssertFalse(flags.t212Invest || flags.t212Isa || flags.t212Sipp || flags.snaptrade || flags.gemini || flags.openai); XCTAssertEqual(flags.aiProvider, "gemini")
        let s: SyncStatus = dec("sync_status"); XCTAssertFalse(s.t212Configured)
        let st: SyncSnaptradeStatus = dec("snaptrade_status"); XCTAssertFalse(st.configured)
        let q: SyncQuota = dec("quota"); XCTAssertEqual(q.maxPer24h, 3)
        let r1: SyncT212Running = dec("t212_running"), r2: SyncSnaptradeRunning = dec("snaptrade_running"); XCTAssertFalse(r1.inProgress || r2.inProgress)
        let hist: [SyncLog] = dec("sync_history"); XCTAssertEqual(hist.count, (raw("sync_history") as! [Any]).count); XCTAssertTrue(hist.allSatisfy { $0.id > 0 && !$0.kind.isEmpty })
        let conns: [SyncSnaptradeConnection] = dec("snaptrade_connections"); XCTAssertTrue(conns.isEmpty)
        let mz: MonzoStatus = dec("monzo_status"); XCTAssertFalse(mz.configured)
    }

    func testEmptyBodiesAndNullsNeverThrow() {
        XCTAssertNoThrow(try ApiClient.decode(json("{}"), as: Dashboard.self))
        XCTAssertNoThrow(try ApiClient.decode(json(#"{"rows":null,"net_worth_total_base":null,"sector_allocation":null}"#), as: Dashboard.self))
        XCTAssertNoThrow(try ApiClient.decode(json("[]"), as: [ManualHoldingOut].self))
        XCTAssertThrowsError(try ApiClient.decode(json(#"{"rows":[{"ticker":"A""#), as: Dashboard.self), "truncated JSON is a clean error")
    }
}
