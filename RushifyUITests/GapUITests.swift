import XCTest

/// Controls the earlier suites did not touch: Holdings sort/exposure, Pulse filters and watchlists, broker status variants, AI states.
final class HoldingsControlsUITests: RushifyUITestCase {
    func testSortAndExposureChipsCanBeSelected() {
        launch(); openMore("holdings"); waitFor(el("holdings_list"))
        for s in ["Value", "P/L", "Name"] { let c = el("holdings_sort_\(s)"); waitFor(c).tap(); XCTAssertTrue(c.isSelected, s) }
        for l in ["Open (no sells)", "Open (reduced)", "Closed (history)", "All"] { let c = el("holdings_exposure_\(l)"); scrollTo(c); c.tap(); XCTAssertTrue(c.isSelected, l) }
    }
}

final class PulseControlsUITests: RushifyUITestCase {
    func testScopeChipSwitchesTheRadarAndBucketsExpand() {
        launch(); tapTab("Pulse"); waitFor(el("pulse_tab_radar"))
        let scope = el("scope_t212:isa"); waitFor(scope).tap(); waitFor(el("scope_overall"))
        el("scope_overall").tap()
        let b = el("bucket_strong_buy"); scrollTo(b); b.tap(); assertText("AAA, BBB"); b.tap(); assertGone(app.staticTexts["AAA, BBB"])
    }

    func testNewsFilterAndRefresh() {
        launch(); tapTab("Pulse"); el("pulse_tab_news").tap()
        waitFor(el("news_filter_all")); el("news_filter_AAA").tap(); XCTAssertTrue(el("news_filter_AAA").isSelected)
        el("news_filter_all").tap(); XCTAssertTrue(el("news_filter_all").isSelected)
        el("news_refresh").tap(); waitFor(el("news_group_AAA"))
    }

    func testWatchlistCreateAddSearchAndDelete() {
        launch(); tapTab("Pulse"); el("pulse_tab_watchlists").tap()
        let name = waitFor(el("watch_new_name")); name.tap(); name.typeText("Tech")
        XCTAssertTrue(el("watch_create").isEnabled)
        el("watch_create").tap()
        el("watchlist_2").tap()
        waitFor(el("watch_add_2")).tap()
        let s = waitFor(el("watch_search")); s.tap(); s.typeText("vod")
        waitFor(el("hit_VOD")); XCTAssertTrue(el("watch_fetch_news_default").exists)
        el("watch_add_2").tap()                              // closes the search
        el("watch_delete_2").tap()
        let ok = waitFor(el("watch_delete_ok")); ok.tap()
    }
}

final class BrokerVariantsUITests: RushifyUITestCase {
    func testSnaptradeNeedsBrokerLinkShowsTheLinkButton() {
        launch("snaptrade_link"); openMore("sync")
        waitFor(el("snaptrade_link_btn"))
    }
    func testSnaptradeReconnectShowsTheReconnectButton() {
        launch("snaptrade_reconnect"); openMore("sync")
        waitFor(el("snaptrade_reconnect_btn"))
    }
    func testLightyearNeedsReconnectExplainsIt() {
        launch("lightyear_reconnect"); openMore("sync")
        let r = el("lightyear_reconnect"); waitFor(r); scrollTo(r)
    }
    func testLightyearAndMonzoSyncNow() {
        launch(); openMore("sync")
        let m = el("monzo_sync"); waitFor(m); scrollTo(m); m.tap(); waitFor(el("monzo_message"))
        let l = el("lightyear_sync"); scrollTo(l); l.tap(); waitFor(el("lightyear_message"))
    }
}

final class AiStatesUITests: RushifyUITestCase {
    func testMissingKeyBlocksSending() {
        launch("ai_nokey"); openMore("ai")
        waitFor(el("ai_not_configured"))
    }
}

final class PerformanceControlsUITests: RushifyUITestCase {
    func testGrowthGranularityChipsToggleAndSelectionIsKept() {
        launch(); openMore("performance"); waitFor(el("growth_chart"))
        let y = waitFor(el("granularity_yearly")); y.tap(); XCTAssertTrue(y.isSelected)
        let m = el("granularity_monthly"); m.tap(); XCTAssertTrue(m.isSelected); XCTAssertFalse(el("granularity_yearly").isSelected)
    }

    func testBenchmarkModeChipsAreSelectable() {
        launch(); openMore("performance"); el("performance_tab_benchmarks").tap(); waitFor(el("benchmark_chart"))
        let chips = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'benchmark_mode_'"))
        XCTAssertGreaterThan(chips.count, 1)
        let second = chips.element(boundBy: 1); second.tap(); XCTAssertTrue(second.isSelected)
    }

    func testDividendSymbolChipAndHowItWorksToggle() {
        launch(); openMore("performance"); el("performance_tab_dividends").tap(); waitFor(el("dividend_chart"))
        let all = waitFor(el("dividend_symbol_all")); all.tap(); XCTAssertTrue(all.isSelected)
        let how = el("dividend_howto"); scrollTo(how); how.tap(); how.tap()
    }
}
