import XCTest
@testable import Rushify

final class LightyearHoldingsTests: XCTestCase {
    private func dec<T: Decodable>(_ s: String) -> T { try! JSONDecoder().decode(T.self, from: Data(s.utf8)) }

    private var rows: [HoldingRow] {
        [
            dec(#"{"ticker":"VWRL.L","source":"lightyear","broker_account_ref":"lightyear:ABC123","broker_label":"Lightyear · ISA","account_kind":"isa","asset_kind":"listed","quantity":"2","market_value_base":"200"}"#),
            dec(#"{"ticker":"CASH.lightyear.1","source":"lightyear","broker_account_ref":"lightyear:ABC123","broker_label":"Lightyear · ISA","account_kind":"isa","asset_kind":"cash","market_value_base":"50"}"#),
            // cash-only account
            dec(#"{"ticker":"CASH.lightyear.2","source":"lightyear","broker_account_ref":"lightyear:CASH9","broker_label":"Lightyear · Cash ISA","account_kind":"cash_isa","asset_kind":"cash","market_value_base":"1000"}"#),
            dec(#"{"ticker":"AAPL_US_EQ","source":"t212","broker_label":"Trading 212 · Invest","account_kind":"invest","asset_kind":"listed","market_value_base":"10"}"#),
        ]
    }
    private var rollups: HoldingsRollups {
        dec(#"""
        {"accounts":[{"source":"lightyear","account_ref":"lightyear:abc123","display_label":"Lightyear · ISA","listed_investments_mv_base_sum":"200"},
                     {"source":"lightyear","account_ref":"lightyear:cash9","display_label":"Lightyear · Cash ISA","listed_investments_mv_base_sum":"0"},
                     {"source":"lightyear","account_ref":"lightyear:gone7","display_label":"Lightyear · Invest"}],
         "lines":[{"source":"lightyear","account_ref":"lightyear:abc123","broker_ticker":"VWRL.L","display_ticker":"VWRL","exposure":"open_full","open_quantity":"2"},
                  {"source":"lightyear","account_ref":"lightyear:abc123","broker_ticker":"OLD.L","display_ticker":"OLD","exposure":"closed_history","open_quantity":"0","fill_row_count":2},
                  {"source":"lightyear","account_ref":"lightyear:gone7","broker_ticker":"GONE","display_ticker":"GONE","exposure":"closed_history","open_quantity":"0"}]}
        """#)
    }
    private func build(_ ex: HoldingsExposureFilter = .all) -> [HoldingsGroup] { HoldingsGroups.build(rows: rows, rollups: rollups, exposure: ex) }

    func testGroupsPerAccountWithBrokerLabelTitleAndRefLowercased() {
        let ly = build().filter { $0.kind == .lightyear }
        XCTAssertEqual(Set(ly.map { $0.name }), ["Lightyear · ISA", "Lightyear · Cash ISA", "Lightyear · Invest"])
        let isa = ly.first { $0.name == "Lightyear · ISA" }!
        XCTAssertEqual(isa.accountRef, "lightyear:abc123"); XCTAssertEqual(isa.account?.accountRef, "lightyear:abc123")
        XCTAssertTrue(isa.brokerLike); XCTAssertEqual(isa.positionCount, 1); XCTAssertEqual(isa.cashValue, 50); XCTAssertEqual(isa.totalValue, 250)
    }
    func testCashOnlyAccountStillRendersAsAGroup() {
        let g = build().first { $0.name == "Lightyear · Cash ISA" }!
        XCTAssertEqual(g.positionCount, 0); XCTAssertEqual(g.cashValue, 1000); XCTAssertEqual(g.totalValue, 1000); XCTAssertEqual(g.rows.count, 1)
        XCTAssertEqual(g.account?.listedInvestmentsMvBaseSum, 0)
    }
    func testGroupsSitAfterT212AndBeforeNothingElseBroker() {
        let kinds = build().map { $0.kind }
        XCTAssertLessThan(kinds.firstIndex(of: .t212)!, kinds.firstIndex(of: .lightyear)!)
    }
    func testClosedHistoryShowsOnItsAccountAndInClosedFilter() {
        let isa = build().first { $0.name == "Lightyear · ISA" }!
        XCTAssertEqual(isa.closed.map { HoldingsLogic.rollupDisplaySymbol($0) }, ["OLD"])
        let closed = build(.closed)
        XCTAssertTrue(closed.contains { $0.kind == .lightyear && $0.closed.contains { $0.brokerTicker == "OLD.L" } })
        XCTAssertTrue(build(.openFull).allSatisfy { $0.closed.isEmpty })
    }
    func testAccountWithOnlyClosedHistoryGetsABlockNamedFromRollupLabel() {
        let g = build().first { $0.accountRef == "lightyear:gone7" }!
        XCTAssertTrue(g.rows.isEmpty); XCTAssertEqual(g.closed.count, 1); XCTAssertEqual(g.kind, .lightyear); XCTAssertEqual(g.name, "Lightyear · Invest")
    }
    func testRollupMatchingUsesBrokerAccountRef() {
        let r = rows[0], cash = rows[1]
        let abc = rollups.lines[0]
        XCTAssertTrue(HoldingsLogic.rollupMatchesListedRow(abc, r))
        XCTAssertEqual(HoldingsLogic.findRollupForRow(r, rollups.lines)?.accountRef, "lightyear:abc123")
        XCTAssertNil(HoldingsLogic.findRollupForRow(cash, rollups.lines))
        var other = r; other.brokerAccountRef = "lightyear:zzz"
        XCTAssertFalse(HoldingsLogic.rollupMatchesListedRow(abc, other))
        other.brokerAccountRef = nil
        XCTAssertFalse(HoldingsLogic.rollupMatchesListedRow(abc, other))
    }
    func testBrokerSourceHelpers() {
        XCTAssertTrue(HoldingsLogic.isBrokerCash(rows[1])); XCTAssertTrue(HoldingsLogic.isBrokerListedEquityRow(rows[0]))
        XCTAssertFalse(HoldingsLogic.isBrokerListedEquityRow(rows[1]))
        XCTAssertEqual(HoldingsLogic.formatRollupAccountLabel("lightyear:abc123"), "Lightyear · abc123")
        XCTAssertEqual(HoldingsLogic.formatRollupAccountLabel("lightyear:abc123", ["lightyear:abc123": "Lightyear · ISA"]), "Lightyear · ISA")
    }
    func testAccountSummariesOrderAndLabels() {
        let s = HoldingsAccountSummaries.build(rollups, rows)
        XCTAssertEqual(s.map { $0.source }, ["lightyear", "lightyear", "lightyear"]); XCTAssertEqual(s.map { $0.label }, ["Lightyear · ISA", "Lightyear · Cash ISA", "Lightyear · Invest"])
        let mixed: HoldingsRollups = dec(#"{"accounts":[{"source":"t212","account_ref":"t212:isa"},{"source":"lightyear","account_ref":"lightyear:a"},{"source":"snaptrade","account_ref":"snaptrade:b"},{"source":"csv","account_ref":"csv:x:isa"}]}"#)
        XCTAssertEqual(HoldingsAccountSummaries.build(mixed, []).map { $0.source }, ["csv", "snaptrade", "lightyear", "t212"])
    }
    func testInsightsInstitutionIsLightyear() {
        for r in rows.prefix(3) { XCTAssertEqual(HoldingsCustodian.institutionKey(r), "Lightyear") }
        let bare: HoldingRow = dec(#"{"ticker":"X","source":"lightyear","asset_kind":"listed"}"#)
        XCTAssertEqual(HoldingsCustodian.institutionKey(bare), "Lightyear")
    }
    func testCashRowsAreNotHomePositions() {
        XCTAssertEqual(HomeLogic.listedPositionCount(rows), 2)   // VWRL + AAPL; both Lightyear cash rows excluded
    }
}
