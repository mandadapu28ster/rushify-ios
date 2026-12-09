import XCTest

/// Property (Beta): the More entry, every state of the screen and every button on it, run against the in-memory property server
/// of UI-test mode (Rushify/Testing/PropertyFixtureStore.swift; figures come from the backend's own equity engine).
class PropertyUITestCase: RushifyUITestCase {
    func openProperty(_ scenario: String = "1") {
        launch(scenario)
        openMore("property")
    }
    func openReadyProperty(_ scenario: String = "1") {
        openProperty(scenario)
        waitFor(el("property_card_valuation"))
    }
    /// Scrolls the property screen until the element is visible (it is in a long ScrollView under the floating bar).
    func reveal(_ id: String) { let e = el(id); waitFor(e); scrollTo(e) }
}

final class PropertyGateUITests: PropertyUITestCase {
    func testPropertyRowWithBetaBadgeIsShownWhenTheServerEnablesIt() {
        launch(); tapTab("More")
        let row = el("menu_property"); waitFor(row); scrollTo(row)
        XCTAssertTrue(row.exists)
        XCTAssertTrue(el("property_beta_badge").exists, "the green Beta badge sits on the row")
        assertText("UK home equity, mortgage, LTV and overpayments")
    }

    func testPropertyRowIsHiddenWhenTheServerHasItOff() {
        launch("nobeta"); tapTab("More")
        waitFor(el("menu_holdings"))
        for id in ["menu_sync", "menu_ai", "menu_performance", "menu_corporate", "menu_connections", "menu_addHolding", "menu_password"] {
            scrollTo(el(id)); XCTAssertTrue(el(id).exists, id)
        }
        XCTAssertFalse(el("menu_property").exists, "no Property row without property_beta_enabled")
        XCTAssertFalse(el("property_beta_badge").exists)
        XCTAssertFalse(app.staticTexts["Property"].exists)
    }

    func testTheRowOpensTheScreenAndBackReturnsToMore() {
        openReadyProperty()
        waitFor(el("property_title")); XCTAssertEqual(label("property_title"), "UK Property Equity")
        XCTAssertFalse(app.tabBars.firstMatch.isHittable, "pushed screens hide the tab bar")
        app.navigationBars.buttons.firstMatch.tap()
        waitFor(el("menu_property"))
    }

    func testForbiddenAccountSeesTheNotEnabledMessageAndNoActions() {
        openProperty("property_forbidden")
        waitFor(el("property_forbidden")); assertText("Property Beta is not enabled for your account.")
        for id in ["property_add", "property_add_first", "property_settings", "property_remove", "property_sync_dashboard"] { XCTAssertFalse(el(id).exists, id) }
    }

    func testServerFailureShowsTheErrorWithARetryThatFailsAgainCleanly() {
        openProperty("property_error")
        waitFor(el("property_error")); assertText("Property service unavailable")
        let retry = app.buttons["Try again"]; waitFor(retry).tap()
        waitFor(el("property_error"))
    }
}

final class PropertyScreenUITests: PropertyUITestCase {
    func testHeaderAndAddressShowTheHomeAndItsUprn() {
        openReadyProperty()
        assertText("My Home: 10 Downing Street London, SW1A 2AA • London")
        assertText("Live UK HPI"); XCTAssertTrue(el("property_beta_badge").exists)
        scrollTo(el("property_address")); XCTAssertEqual(label("property_uprn"), "UPRN: 10033555914")
        assertText("Official HPI: 2026-09 (Westminster)")
        assertText("Semi-Detached House • Repayment • 4.5% • 25 yrs")
    }

    func testFourStatCardsShowTheEngineFigures() {
        openReadyProperty()
        XCTAssertTrue(el("property_card_valuation").label.contains("£402,535")); XCTAssertTrue(el("property_card_valuation").label.contains("+£52,535 (+15.0%)"))
        XCTAssertTrue(el("property_card_valuation").label.contains("Purchase: £350,000 (2022-01)"))
        scrollTo(el("property_card_mortgage"))
        XCTAssertTrue(el("property_card_mortgage").label.contains("£267,141")); XCTAssertTrue(el("property_card_mortgage").label.contains("£47,859 paid down")); XCTAssertTrue(el("property_card_mortgage").label.contains("£1,951 / mo"))
        scrollTo(el("property_card_equity"))
        XCTAssertTrue(el("property_card_equity").label.contains("£135,394")); XCTAssertTrue(el("property_card_equity").label.contains("+£100,394 profit")); XCTAssertTrue(el("property_card_equity").label.contains("£35,000"))
        scrollTo(el("property_card_ltv"))
        XCTAssertTrue(el("property_card_ltv").label.contains("66.4%")); XCTAssertTrue(el("property_card_ltv").label.contains("Competitive Tier (60-75%)")); XCTAssertTrue(el("property_card_ltv").label.contains("90.0%"))
    }

    func testLandRegistryRecordAndTheSalesHistorySheetOpensAndCloses() {
        openReadyProperty()
        reveal("property_sales_banner")
        assertText("£330,000 on 15 Dec 2021")
        assertText("+£72,535 (+22.0%) capital growth since last sale", contains: true)
        let button = el("property_sales_history"); XCTAssertEqual(button.label, "View Sales History (2)")
        scrollTo(button); button.tap()
        waitFor(el("property_sales_sheet"))
        waitFor(el("property_sale_0")); XCTAssertTrue(el("property_sale_0").label.contains("15 Dec 2021")); XCTAssertTrue(el("property_sale_0").label.contains("£330,000"))
        XCTAssertTrue(el("property_sale_1").label.contains("£210,000")); XCTAssertTrue(el("property_sale_1").label.contains("1 Jun 2012"))
        el("property_sales_close").tap(); assertGone(el("property_sales_sheet"))
    }

    func testLtvMilestonesShowAchievedLockedAndTheNextTarget() {
        openReadyProperty()
        reveal("property_milestones")
        for (i, name, state) in [(0, "90% LTV", "Achieved"), (1, "85% LTV", "Achieved"), (2, "80% LTV", "Achieved"), (3, "75% LTV (Standard Best Rates)", "Achieved"), (4, "60% LTV (Lowest Market Rates)", "Locked")] {
            let m = el("property_milestone_\(i)"); scrollTo(m)
            XCTAssertTrue(m.label.contains(name) && m.label.contains(state), "\(name) is \(state): \(m.label)")
        }
        scrollTo(el("property_next_milestone"))
        XCTAssertTrue(label("property_next_milestone").contains("6.4% away from unlocking the 60% LTV (Lowest Market Rates) tier"), label("property_next_milestone"))
        XCTAssertTrue(label("property_next_milestone").contains("£25,620"))
    }

    func testEquityBreakdownListsTheFourItemsAndTheTermElapsed() {
        openReadyProperty()
        reveal("property_breakdown")
        for (id, text) in [("growth", "£52,535"), ("principal", "£47,859"), ("deposit", "£35,000"), ("interest", "£62,392")] {
            let r = el("property_breakdown_\(id)"); scrollTo(r); XCTAssertTrue(r.label.contains(text), "\(id): \(r.label)")
        }
        scrollTo(el("property_term_elapsed")); XCTAssertTrue(label("property_term_elapsed").contains("57 mos (4.8 yrs) • 243 mos left"))
    }

    func testPortfolioViewTogglesTheOverviewCard() {
        openReadyProperty()
        XCTAssertFalse(el("property_portfolio").exists)
        scrollTo(el("property_portfolio_toggle")); XCTAssertEqual(value("property_portfolio_toggle"), "off")
        el("property_portfolio_toggle").tap()
        waitFor(el("property_portfolio")); XCTAssertEqual(value("property_portfolio_toggle"), "on")
        assertText("Combined assets across 1 homes"); assertText("1 / 3")
        XCTAssertTrue(el("property_portfolio_item_0").label.contains("My Home"))
        el("property_portfolio_toggle").tap(); assertGone(el("property_portfolio"))
    }

    func testSyncToDashboardReportsTheServerMessage() {
        openReadyProperty()
        XCTAssertFalse(el("property_sync_message").exists)
        el("property_sync_dashboard").tap()
        waitFor(el("property_sync_message")); XCTAssertTrue(label("property_sync_message").contains("Successfully synced My Home to your dashboard."))
    }

    func testSyncToDashboardFailureIsShown() {
        openReadyProperty("property_syncfail")
        el("property_sync_dashboard").tap()
        waitFor(el("property_sync_message")); XCTAssertTrue(label("property_sync_message").contains("Failed to sync to dashboard: Dashboard sync failed."))
    }

    func testSyncLiveDataReloadsTheFigures() {
        openReadyProperty()
        el("property_refresh").tap()
        waitFor(el("property_card_valuation")); XCTAssertTrue(el("property_refresh").isEnabled)
        assertText("Updated", contains: true)
    }

    func testPullToRefreshKeepsTheScreen() {
        openReadyProperty()
        app.swipeDown(); waitFor(el("property_card_valuation"))
    }
}

final class PropertyChartUITests: PropertyUITestCase {
    func testThreeViewsSwitchTheHeadingAndTheOverpaymentPanelAppearsOnlyInItsView() {
        openReadyProperty()
        reveal("property_chart_section")
        scrollTo(el("property_view_historical"))
        XCTAssertEqual(label("property_chart_heading"), "(Month by month actuals)")
        XCTAssertFalse(el("property_overpay_panel").exists); waitFor(el("property_chart"))
        el("property_view_forecast").tap()
        XCTAssertEqual(label("property_chart_heading"), "(5-Year Future Projection at +3% p.a.)")
        XCTAssertFalse(el("property_overpay_panel").exists)
        el("property_view_overpayment").tap()
        waitFor(el("property_overpay_panel")); XCTAssertEqual(label("property_chart_heading"), "(Overpayment Early Payoff vs Standard Schedule)")
        el("property_view_historical").tap()
        assertGone(el("property_overpay_panel")); XCTAssertEqual(label("property_chart_heading"), "(Month by month actuals)")
    }

    func testChartReadoutShowsTheLatestMonthAndTheSeriesValues() {
        openReadyProperty()
        reveal("property_chart_readout")
        XCTAssertEqual(label("property_chart_readout_date"), "Sep 2026")
        XCTAssertTrue(el("property_chart_readout").exists)
        assertText("£402,535"); assertText("£135,394")
        scrollTo(el("property_view_forecast")); el("property_view_forecast").tap()
        scrollTo(el("property_chart_readout_date")); XCTAssertNotEqual(label("property_chart_readout_date"), "Sep 2026", "the forecast ends later")
    }

    func testOverpaymentPresetsChangeTheWhatIfAndTheSelection() {
        openReadyProperty()
        reveal("property_view_overpayment"); el("property_view_overpayment").tap()
        waitFor(el("property_overpay_panel")); scrollTo(el("property_preset_50"))
        XCTAssertEqual(value("property_overpay_input"), "200", "starts from the home's own £200")
        let before = label("property_impact_interest_saved")
        el("property_preset_500").tap()
        XCTAssertEqual(value("property_overpay_input"), "500")
        XCTAssertNotEqual(label("property_impact_interest_saved"), before, "more overpayment saves a different amount")
        XCTAssertTrue(el("property_preset_500").isSelected); XCTAssertFalse(el("property_preset_200").isSelected)
        let at500 = label("property_impact_time_saved")
        el("property_preset_50").tap(); XCTAssertEqual(value("property_overpay_input"), "50"); XCTAssertNotEqual(label("property_impact_time_saved"), at500)
        el("property_preset_100").tap(); XCTAssertEqual(value("property_overpay_input"), "100"); XCTAssertTrue(el("property_preset_100").isSelected)
        el("property_preset_200").tap(); XCTAssertEqual(value("property_overpay_input"), "200"); XCTAssertEqual(label("property_impact_interest_saved"), before)
        XCTAssertTrue(label("property_impact_free_date").contains("Standard:"))
        XCTAssertTrue(label("property_impact_status").contains("Debt-Free")); XCTAssertTrue(label("property_impact_time_saved").contains("payments avoided"))
    }

    func testTypingAnOverpaymentAndClearingItShowsTheStandardSchedule() {
        openReadyProperty()
        reveal("property_view_overpayment"); el("property_view_overpayment").tap()
        waitFor(el("property_overpay_panel")); scrollTo(el("property_overpay_input"))
        replaceText(el("property_overpay_input"), "0")
        XCTAssertTrue(label("property_impact_status").contains("Standard Schedule"), label("property_impact_status"))
        XCTAssertTrue(label("property_impact_time_saved").contains("0 yrs 0 mos"))
        replaceText(el("property_overpay_input"), "350")
        XCTAssertTrue(label("property_impact_status").contains("Debt-Free"))
        XCTAssertFalse(el("property_preset_500").isSelected); XCTAssertFalse(el("property_preset_200").isSelected)
    }
}

final class PropertyHomesUITests: PropertyUITestCase {
    func testSwitchingBetweenThreeHomesShowsEachOneAndMarksTheSelection() {
        openReadyProperty("property_three")
        for (i, name) in ["My Home", "Buy to Let", "Flat Three"].enumerated() { scrollTo(el("property_home_\(i)")); XCTAssertEqual(label("property_home_\(i)"), name) }
        XCTAssertTrue(el("property_home_0").isSelected)
        scrollTo(el("property_home_1")); el("property_home_1").tap()
        assertText("Buy to Let: 4 Station Road Didcot, OX11 6GS • London")
        XCTAssertTrue(el("property_home_1").isSelected); XCTAssertFalse(el("property_home_0").isSelected)
        scrollTo(el("property_home_2")); el("property_home_2").tap()
        assertText("Flat Three: Flat 3 Piccadilly Court Manchester, M1 1AE • London")
        scrollTo(el("property_address")); XCTAssertEqual(label("property_uprn"), "UPRN: Not set (open Settings to select)")
    }

    func testPortfolioViewListsEveryHomeAndTotalsThem() {
        openReadyProperty("property_three")
        scrollTo(el("property_portfolio_toggle")); el("property_portfolio_toggle").tap()
        waitFor(el("property_portfolio")); assertText("Combined assets across 3 homes"); assertText("3 / 3")
        for (i, name) in ["My Home", "Buy to Let", "Flat Three"].enumerated() { XCTAssertTrue(el("property_portfolio_item_\(i)").label.contains(name), name) }
        assertText("£1,207,605")      // three homes at £402,535
        assertText("LTV 66.4%")
        scrollTo(el("property_home_1")); el("property_home_1").tap()
        assertGone(el("property_portfolio"), 5)
    }

    func testTheThreeHomeLimitDisablesAddAndExplainsWhy() {
        openReadyProperty("property_three")
        let add = el("property_add"); scrollTo(add)
        XCTAssertEqual(add.label, "+ Add Home (3/3)"); XCTAssertFalse(add.isEnabled)
        waitFor(el("property_cap_note")); assertText("Maximum 3 homes reached. Delete a home to add another.")
    }

    func testAddingHomesFromTheScreenFillsTheLimitStepByStep() {
        openReadyProperty()
        scrollTo(el("property_add")); XCTAssertEqual(label("property_add"), "+ Add Home (1/3)"); XCTAssertTrue(el("property_add").isEnabled)
        XCTAssertFalse(el("property_cap_note").exists)
        for n in 2...3 {
            scrollTo(el("property_add")); el("property_add").tap()
            waitFor(el("property_form")); XCTAssertEqual(value("pf_name"), "Home \(n)")
            replaceText(el("pf_postcode"), n == 2 ? "OX11 6GS" : "M1 1AE")
            scrollIntoView(el("pf_save")); el("pf_save").tap()
            assertGone(el("property_form"), 8)
            waitFor(el("property_home_\(n - 1)"))
        }
        scrollTo(el("property_add")); XCTAssertEqual(label("property_add"), "+ Add Home (3/3)"); XCTAssertFalse(el("property_add").isEnabled)
        XCTAssertTrue(el("property_cap_note").exists)
    }

    func testRemovingTheShownHomeAsksFirstThenFallsBackToTheNextOne() {
        openReadyProperty("property_three")
        el("property_remove").tap()
        let alert = waitFor(app.alerts.firstMatch); XCTAssertTrue(alert.staticTexts["Remove \"My Home\"?"].exists)
        alert.buttons["Cancel"].tap(); assertGone(app.alerts.firstMatch)
        scrollTo(el("property_home_2")); XCTAssertTrue(el("property_home_0").exists, "cancelling removes nothing")
        el("property_remove").tap()
        waitFor(app.alerts.firstMatch).buttons["Remove"].firstMatch.tap()
        assertGone(el("property_home_2"), 8)
        waitFor(el("property_home_1")); XCTAssertEqual(label("property_home_0"), "Buy to Let")
        scrollTo(el("property_add")); XCTAssertTrue(el("property_add").isEnabled, "a slot is free again"); XCTAssertEqual(label("property_add"), "+ Add Home (2/3)")
    }

    func testRemovingTheLastHomeReturnsToTheEmptyState() {
        openReadyProperty()
        el("property_remove").tap()
        waitFor(app.alerts.firstMatch).buttons["Remove"].firstMatch.tap()
        waitFor(el("property_empty")); waitFor(el("property_add_first"))
        XCTAssertFalse(el("property_remove").exists)
    }
}

final class PropertyFormUITests: PropertyUITestCase {
    private func openAddForm() { openProperty("property_empty"); waitFor(el("property_add_first")).tap(); waitFor(el("property_form")) }

    func testEmptyStateExplainsTheFeatureAndOffersToAddAHome() {
        openProperty("property_empty")
        waitFor(el("property_empty"))
        assertText("Track Your Home Equity"); assertText("Official Land Registry"); assertText("UK House Price Index"); assertText("Dashboard Sync")
        XCTAssertEqual(label("property_add_first"), "+ Add Your Home")
        XCTAssertFalse(el("property_add").exists); XCTAssertFalse(el("property_sync_dashboard").exists)
    }

    func testAddFormStartsWithTheWebDefaults() {
        openAddForm()
        XCTAssertEqual(label("pf_title"), "Add New Home")
        XCTAssertEqual(value("pf_name"), "Home 1"); XCTAssertEqual(value("pf_price"), "300000"); XCTAssertEqual(value("pf_date"), "2022-01")
        XCTAssertEqual(value("pf_deposit"), "60000"); XCTAssertEqual(value("pf_rate"), "4.5"); XCTAssertEqual(value("pf_term"), "25"); XCTAssertEqual(value("pf_overpay"), "0")
        XCTAssertTrue(el("pf_type_semi-detached").isSelected); XCTAssertEqual(value("pf_interest_only"), "0")
        XCTAssertEqual(el("pf_save").label, "Add Property"); XCTAssertFalse(el("pf_remove").exists, "nothing to remove on a new home")
    }

    func testEveryFieldIsValidatedBeforeAnythingIsSent() {
        openAddForm()
        scrollIntoView(el("pf_save")); el("pf_save").tap()
        waitFor(el("pf_postcode_error")); XCTAssertEqual(label("pf_postcode_error"), "Enter the UK postcode.")
        XCTAssertTrue(el("property_form").exists, "the form stays open")
        replaceText(el("pf_postcode"), "NOPE")
        scrollIntoView(el("pf_save")); el("pf_save").tap()
        XCTAssertEqual(label("pf_postcode_error"), "That is not a valid UK postcode.")
        replaceText(el("pf_name"), "")
        replaceText(el("pf_price"), "500"); replaceText(el("pf_date"), "2099-01"); replaceText(el("pf_deposit"), "999999")
        replaceText(el("pf_rate"), "30"); replaceText(el("pf_term"), "50"); replaceText(el("pf_overpay"), "-4")
        scrollIntoView(el("pf_save")); el("pf_save").tap()
        let expected = ["pf_name_error": "Give the home a name.", "pf_price_error": "Purchase price must be at least £1,000.", "pf_date_error": "Purchase date cannot be in the future.",
                        "pf_deposit_error": "Deposit cannot be more than the purchase price.", "pf_rate_error": "Interest rate must be between 0% and 25%.",
                        "pf_term_error": "Mortgage term must be 1 to 40 years.", "pf_overpay_error": "Overpayment cannot be negative."]
        for (id, text) in expected { scrollIntoView(el(id)); XCTAssertEqual(label(id), text, id) }
        replaceText(el("pf_date"), "2022-1"); scrollIntoView(el("pf_save")); el("pf_save").tap()
        scrollIntoView(el("pf_date_error")); XCTAssertEqual(label("pf_date_error"), "Use YYYY-MM, for example 2022-01.")
    }

    func testErrorsClearAsTheFieldsAreFixedAndAValidFormSavesTheHome() {
        openAddForm()
        scrollIntoView(el("pf_save")); el("pf_save").tap(); waitFor(el("pf_postcode_error"))
        replaceText(el("pf_postcode"), "ox116gs")
        assertGone(el("pf_postcode_error"), 5)
        XCTAssertEqual(value("pf_postcode"), "OX116GS", "the field upper-cases what is typed")
        replaceText(el("pf_name"), "Didcot Home")
        scrollIntoView(el("pf_save")); el("pf_save").tap()
        assertGone(el("property_form"), 8)
        waitFor(el("property_card_valuation")); waitFor(el("property_headline"))
        XCTAssertTrue(label("property_headline").hasPrefix("Didcot Home:"), label("property_headline"))
        XCTAssertEqual(label("property_home_0"), "Didcot Home")
    }

    func testPropertyTypeChipsAndTheInterestOnlySwitchChangeTheForm() {
        openAddForm()
        for k in ["detached", "terraced", "flat", "all", "semi-detached"] {
            let chip = el("pf_type_\(k)"); scrollIntoView(chip); chip.tap()
            XCTAssertTrue(chip.isSelected, k)
        }
        XCTAssertFalse(el("pf_type_detached").isSelected)
        let sw = el("pf_interest_only"); scrollIntoView(sw)
        XCTAssertEqual(value("pf_interest_only"), "0")
        sw.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        XCTAssertEqual(value("pf_interest_only"), "1")
    }

    func testCloseButtonAndCancelBothLeaveWithoutSaving() {
        openAddForm()
        el("pf_close").tap(); assertGone(el("property_form"))
        XCTAssertTrue(el("property_add_first").exists, "still empty")
        el("property_add_first").tap(); waitFor(el("property_form"))
        scrollIntoView(el("pf_cancel")); el("pf_cancel").tap(); assertGone(el("property_form"))
        XCTAssertTrue(el("property_add_first").exists)
    }

    func testPostcodeLookupListsAddressesPickCollapsesToACardAndAutoFillsFromTheSoldRecord() {
        openAddForm()
        replaceText(el("pf_postcode"), "SW1A 2AA")
        el("pf_find").tap()
        waitFor(el("pf_addresses")); assertText("2 addresses found.")
        XCTAssertEqual(label("pf_addr_0"), "10 Downing Street London"); XCTAssertEqual(label("pf_addr_1"), "11 Downing Street London")
        XCTAssertFalse(el("pf_uprn_0").exists, "the UPRN comes from the chosen address, so there is no second list to scroll")
        XCTAssertFalse(el("pf_more_hint").exists, "two addresses fit: no 'showing N of M' hint")
        scrollIntoView(el("pf_addr_0")); el("pf_addr_0").tap()
        // The list collapses into a card with the address and its UPRN.
        waitFor(el("pf_selected")); assertGone(el("pf_addresses"), 5)
        XCTAssertEqual(label("pf_selected_address"), "10 Downing Street London"); XCTAssertEqual(label("pf_selected_uprn"), "UPRN: 10033555914")
        XCTAssertEqual(value("pf_address"), "10 Downing Street London")
        waitFor(el("pf_staged")); assertText("Official completion record: £330,000 on 15 Dec 2021 (Freehold semi-detached)")
        scrollIntoView(el("pf_autofill")); el("pf_autofill").tap()
        XCTAssertEqual(value("pf_price"), "330000"); XCTAssertEqual(value("pf_deposit"), "66000"); XCTAssertEqual(value("pf_date"), "2021-12")
        // Change address reopens the list; choosing number 11 swaps the card and drops the sold-record block.
        scrollIntoView(el("pf_change_address")); el("pf_change_address").tap()
        waitFor(el("pf_addresses")); assertGone(el("pf_selected"), 5)
        scrollIntoView(el("pf_addr_1")); el("pf_addr_1").tap()
        waitFor(el("pf_selected")); XCTAssertEqual(label("pf_selected_address"), "11 Downing Street London")
        XCTAssertEqual(label("pf_selected_uprn"), "UPRN: 100023336956")
        assertGone(el("pf_staged"), 5)                                            // no sold record for number 11
    }

    func testManyAddressesShowASixItemShortListThatTheFilterNarrowsAndPickingCollapsesIt() {
        openAddForm()
        replaceText(el("pf_postcode"), "M1 1AE"); el("pf_find").tap()
        waitFor(el("pf_addresses")); assertText("9 addresses found.")
        for i in 0...5 { XCTAssertTrue(el("pf_addr_\(i)").exists, "address \(i) is in the first page") }
        XCTAssertFalse(el("pf_addr_6").exists, "only six are listed at once")
        XCTAssertEqual(label("pf_more_hint"), "Showing 6 of 9. Type a house number or street to narrow it down.")
        replaceText(el("pf_filter"), "7 high")
        waitFor(el("pf_addr_6")); XCTAssertEqual(label("pf_addr_6"), "7 High Street Manchester")
        XCTAssertFalse(el("pf_addr_0").exists); assertGone(el("pf_more_hint"), 5)
        replaceText(el("pf_filter"), "zzz")
        waitFor(el("pf_no_match")); XCTAssertFalse(el("pf_addr_6").exists)
        replaceText(el("pf_filter"), "9 high"); waitFor(el("pf_addr_8"))
        el("pf_addr_8").tap()
        waitFor(el("pf_selected")); assertGone(el("pf_addresses"), 5)
        XCTAssertEqual(label("pf_selected_address"), "9 High Street Manchester"); XCTAssertEqual(label("pf_selected_uprn"), "UPRN: 200000000009")
        XCTAssertTrue(el("pf_price").waitForExistence(timeout: 5), "the form is ready for the purchase details")
    }

    func testFindAddressesButtonStaysAlignedWithThePostcodeFieldEvenWithAnError() {
        openAddForm()
        let field = el("pf_postcode"), button = el("pf_find")
        waitFor(button)
        func assertAligned(_ when: String) {
            XCTAssertEqual(field.frame.midY, button.frame.midY, accuracy: 2, "button is vertically centred on the input \(when)")
            XCTAssertGreaterThanOrEqual(button.frame.minX, field.frame.maxX, "button sits to the right of the input \(when)")
            XCTAssertEqual(field.frame.height, button.frame.height, accuracy: 2, "same height as the input \(when)")
        }
        assertAligned("when empty")
        replaceText(field, "ABC"); button.tap(); waitFor(el("pf_lookup_message"))
        assertAligned("after an invalid postcode")
        scrollIntoView(el("pf_save")); el("pf_save").tap()
        waitFor(el("pf_postcode_error")); scrollIntoView(button)
        assertAligned("with the field error showing")
    }

    func testLookupProblemsAreExplained() {
        openAddForm()
        el("pf_find").tap(); waitFor(el("pf_lookup_message")); XCTAssertEqual(label("pf_lookup_message"), "Enter a postcode first.")
        replaceText(el("pf_postcode"), "ABC"); el("pf_find").tap()
        XCTAssertEqual(label("pf_lookup_message"), "That is not a valid UK postcode.")
        replaceText(el("pf_postcode"), "RL1 1RL"); el("pf_find").tap()
        assertText("Too many lookups. Please slow down."); XCTAssertFalse(el("pf_addresses").exists)
        replaceText(el("pf_postcode"), "NF1 1NF"); el("pf_find").tap()
        assertText("No addresses found for NF1 1NF. You can still type the address.")
        replaceText(el("pf_postcode"), "ZZ9 9ZZ"); el("pf_find").tap()
        assertText("Postcode 'ZZ99ZZ' not found in UK database")
    }

    func testTheServerRefusingToSaveKeepsTheFormOpenWithTheReason() {
        openProperty("property_savefail"); waitFor(el("property_card_valuation"))
        scrollTo(el("property_add")); el("property_add").tap(); waitFor(el("property_form"))
        replaceText(el("pf_postcode"), "OX11 6GS")
        scrollIntoView(el("pf_save")); el("pf_save").tap()
        waitFor(el("pf_save_error")); XCTAssertTrue(label("pf_save_error").contains("Failed to save property: Could not save property."))
        XCTAssertTrue(el("property_form").exists)
    }

    func testSettingsOpensTheHomeForEditingAndSavesChanges() {
        openReadyProperty()
        el("property_settings").tap(); waitFor(el("property_form"))
        XCTAssertEqual(label("pf_title"), "Settings for My Home")
        XCTAssertEqual(value("pf_name"), "My Home"); XCTAssertEqual(value("pf_postcode"), "SW1A 2AA"); XCTAssertEqual(value("pf_address"), "10 Downing Street London")
        XCTAssertEqual(value("pf_price"), "350000"); XCTAssertEqual(value("pf_date"), "2022-01"); XCTAssertEqual(value("pf_deposit"), "35000")
        XCTAssertEqual(value("pf_rate"), "4.5"); XCTAssertEqual(value("pf_term"), "25"); XCTAssertEqual(value("pf_overpay"), "200")
        XCTAssertTrue(el("pf_type_semi-detached").isSelected)
        XCTAssertEqual(el("pf_save").label, "Save Settings")
        replaceText(el("pf_name"), "Renamed Home")
        scrollIntoView(el("pf_save")); el("pf_save").tap()
        assertGone(el("property_form"), 8)
        waitFor(el("property_headline")); XCTAssertTrue(label("property_headline").hasPrefix("Renamed Home:"), label("property_headline"))
        XCTAssertEqual(label("property_home_0"), "Renamed Home")
    }

    func testRemovePropertyInsideSettingsAsksFirstAndCancelKeepsTheHome() {
        openReadyProperty()
        el("property_settings").tap(); waitFor(el("property_form"))
        scrollIntoView(el("pf_remove")); el("pf_remove").tap()
        let alert = waitFor(app.alerts.firstMatch); alert.buttons["Cancel"].tap()
        XCTAssertTrue(el("property_form").exists)
        el("pf_remove").tap()
        waitFor(app.alerts.firstMatch).buttons["Remove"].firstMatch.tap()
        assertGone(el("property_form"), 8); waitFor(el("property_empty"))
    }
}

/// "Current valuation (£)": the user's own figure instead of the UK HPI estimate (shared with the linked Holdings line).
final class PropertyValuationUITests: PropertyUITestCase {
    private let estimateNote = "Area estimate (UK House Price Index): £402,535. Enter your own figure to replace it."
    private func openSettings(_ scenario: String = "1") {
        openReadyProperty(scenario)
        el("property_settings").tap(); waitFor(el("property_form"))
        scrollIntoView(el("pf_valuation"))
    }
    /// An empty text field reports "" (or its placeholder) as its value.
    private func isEmptyField(_ id: String) -> Bool { let v = value(id); return v.isEmpty || v == el(id).placeholderValue }
    private func save() { scrollIntoView(el("pf_save")); el("pf_save").tap(); assertGone(el("property_form"), 8) }

    func testFieldIsEmptyAndTheNoteShowsTheAreaEstimateWhenEditing() {
        openSettings()
        XCTAssertEqual(el("pf_valuation").label, "Current valuation (£)")
        XCTAssertTrue(isEmptyField("pf_valuation"), "empty: only the placeholder shows")
        XCTAssertEqual(el("pf_valuation").placeholderValue, "Automatic area estimate")
        XCTAssertEqual(label("pf_valuation_note"), estimateNote)
        XCTAssertFalse(el("pf_use_estimate").exists, "nothing to clear yet")
        XCTAssertFalse(el("pf_valuation_error").exists)
    }

    func testANewHomeGetsTheGenericNoteWithoutAnEstimate() {
        openProperty("property_empty"); waitFor(el("property_add_first")).tap(); waitFor(el("property_form"))
        scrollIntoView(el("pf_valuation"))
        XCTAssertEqual(label("pf_valuation_note"), "Leave empty to use the area estimate (UK House Price Index), or enter your own figure.")
        XCTAssertFalse(el("pf_use_estimate").exists)
    }

    func testTypingAFigureChangesTheNoteAndShowsTheButtonWhichClearsIt() {
        openSettings()
        el("pf_valuation").tap(); el("pf_valuation").typeText("475000")
        XCTAssertEqual(label("pf_valuation_note"), "Your figure. It is also used for this home on your Holdings page.")
        waitFor(el("pf_use_estimate")); XCTAssertEqual(el("pf_use_estimate").label, "Use automatic estimate")
        el("pf_use_estimate").tap()
        assertGone(el("pf_use_estimate"))
        XCTAssertTrue(isEmptyField("pf_valuation")); XCTAssertEqual(label("pf_valuation_note"), estimateNote)
    }

    func testSavingAFigureShowsItOnThePropertyScreenAndReopeningShowsItAgain() {
        openSettings()
        el("pf_valuation").tap(); el("pf_valuation").typeText("475000")
        save()
        waitFor(el("property_valuation_source"))
        XCTAssertEqual(label("property_valuation_source"), "Your valuation")
        let card = el("property_card_valuation").label
        XCTAssertTrue(card.contains("£475,000") && card.contains("+£125,000 (+35.7%)"), card)
        scrollTo(el("property_card_equity")); XCTAssertTrue(el("property_card_equity").label.contains("£207,859"), el("property_card_equity").label)
        scrollTo(el("property_card_ltv")); XCTAssertTrue(el("property_card_ltv").label.contains("56.2%"), el("property_card_ltv").label)
        scrollTo(el("property_settings")); el("property_settings").tap(); waitFor(el("property_form"))
        scrollIntoView(el("pf_valuation"))
        XCTAssertEqual(value("pf_valuation"), "475000", "reopening shows the saved figure")
        XCTAssertEqual(label("pf_valuation_note"), "Your figure. It is also used for this home on your Holdings page.")
        waitFor(el("pf_use_estimate"))
    }

    func testClearingTheFigureAndSavingGoesBackToTheEstimate() {
        openSettings()
        el("pf_valuation").tap(); el("pf_valuation").typeText("475000")
        save(); waitFor(el("property_valuation_source"))
        scrollTo(el("property_settings")); el("property_settings").tap(); waitFor(el("property_form")); scrollIntoView(el("pf_valuation"))
        waitFor(el("pf_use_estimate")).tap()
        save()
        assertGone(el("property_valuation_source"), 8)
        XCTAssertTrue(el("property_card_valuation").label.contains("£402,535"), el("property_card_valuation").label)
        scrollTo(el("property_settings")); el("property_settings").tap(); waitFor(el("property_form")); scrollIntoView(el("pf_valuation"))
        XCTAssertTrue(isEmptyField("pf_valuation")); XCTAssertEqual(label("pf_valuation_note"), estimateNote)
    }

    func testInvalidFiguresAreRefusedWithAReasonAndNothingIsSent() {
        openSettings()
        for bad in ["0", "abc", "-5"] {
            replaceText(el("pf_valuation"), bad)
            scrollIntoView(el("pf_save")); el("pf_save").tap()
            scrollIntoView(el("pf_valuation_error"))
            XCTAssertEqual(label("pf_valuation_error"), "Current valuation must be a positive amount, or leave it empty to use the area estimate.", bad)
            XCTAssertTrue(el("property_form").exists, "the form stays open for '\(bad)'")
        }
        replaceText(el("pf_valuation"), "")
        assertGone(el("pf_valuation_error"), 5)
        scrollIntoView(el("pf_cancel")); el("pf_cancel").tap(); assertGone(el("property_form"))
        XCTAssertFalse(el("property_valuation_source").exists, "nothing was saved")
        XCTAssertTrue(el("property_card_valuation").label.contains("£402,535"))
    }

    func testANewHomeCanBeAddedWithItsOwnValuation() {
        openProperty("property_empty"); waitFor(el("property_add_first")).tap(); waitFor(el("property_form"))
        replaceText(el("pf_postcode"), "OX11 6GS")
        scrollIntoView(el("pf_valuation")); el("pf_valuation").tap(); el("pf_valuation").typeText("500000")
        save()
        waitFor(el("property_valuation_source"))
        XCTAssertTrue(el("property_card_valuation").label.contains("£500,000"), el("property_card_valuation").label)
    }

    func testRemoveStillWorksFromTheFormWithAValuationSet() {
        openSettings()
        el("pf_valuation").tap(); el("pf_valuation").typeText("475000")
        scrollIntoView(el("pf_remove")); el("pf_remove").tap()
        waitFor(app.alerts.firstMatch).buttons["Remove"].firstMatch.tap()
        assertGone(el("property_form"), 8); waitFor(el("property_empty"))
    }

    func testTheSourceCaptionIsNotShownForTheAreaEstimate() {
        openReadyProperty()
        XCTAssertFalse(el("property_valuation_source").exists)
    }
}

/// A Holdings line created by the Property sync ("PROP_home-1": no opened date, no opening amount) is one figure with the Property page.
final class PropertyLinkedHoldingUITests: PropertyUITestCase {
    private func openHoldingsLine(_ scenario: String) {
        launch(scenario); openFromMore("Holdings"); waitFor(el("holdings_list"))
        let g = el("group_property__manual entry"); scrollTo(g); waitFor(g).tap()
        let row = el("holding_row_NWRE.1"); scrollTo(row); waitFor(row).tap()
        waitFor(el("holding_detail"))
        scrollTo(el("act_values")); el("act_values").tap()
        waitFor(el("manual_form")); waitFor(el("f_home"))
    }
    /// The edit form closes back onto the holding's detail sheet: swipe that down too, then go back to the More list.
    private func backToMore() {
        var n = 0
        while el("holding_detail").exists && n < 4 { app.swipeDown(velocity: .fast); n += 1 }
        assertGone(el("holding_detail"), 5)
        app.navigationBars.buttons.firstMatch.tap(); waitFor(app.tabBars.firstMatch)
    }

    func testALinkedLineShowsTheNoteAndFillsInThePurchaseMonthAndDepositTheServerRequires() {
        openHoldingsLine("property_linked")
        XCTAssertEqual(label("f_linked_note"), "Linked to your Property page: editing this updates the home there too")
        XCTAssertEqual(value("f_home"), "402535")
        XCTAssertEqual(value("f_opened"), "2022-01-01", "the home's purchase month (fixture: 2022-01), first day")
        XCTAssertEqual(value("f_opening"), "35000", "the home's cash deposit, not its value")
        waitFor(el("f_basis_note"))
    }

    func testEditingTheHomeValueReachesThePropertyScreen() {
        openHoldingsLine("property_linked")
        replaceText(el("f_home"), "520000")
        scrollIntoView(el("form_save")); el("form_save").tap()
        assertGone(el("manual_form"), 8)
        backToMore(); openMore("property")
        waitFor(el("property_valuation_source")); XCTAssertEqual(label("property_valuation_source"), "Your valuation")
        XCTAssertTrue(el("property_card_valuation").label.contains("£520,000"), el("property_card_valuation").label)
        scrollTo(el("property_settings")); el("property_settings").tap(); waitFor(el("property_form")); scrollIntoView(el("pf_valuation"))
        XCTAssertEqual(value("pf_valuation"), "520000")
    }

    func testAZeroHomeValueIsRefusedBecauseThePropertyPageCouldNotFollow() {
        openHoldingsLine("property_linked")
        replaceText(el("f_home"), "0")
        scrollIntoView(el("form_save")); el("form_save").tap()
        waitFor(el("form_error")); XCTAssertTrue(label("form_error").contains("Enter a home value above zero"), label("form_error"))
        XCTAssertTrue(el("manual_form").exists)
    }

    func testAValuationSavedOnThePropertyPageShowsOnTheHoldingsLine() {
        launch("property_linked"); openMore("property"); waitFor(el("property_card_valuation"))
        el("property_settings").tap(); waitFor(el("property_form")); scrollIntoView(el("pf_valuation"))
        el("pf_valuation").tap(); el("pf_valuation").typeText("475000")
        scrollIntoView(el("pf_save")); el("pf_save").tap(); assertGone(el("property_form"), 8)
        backToMore()
        openMore("holdings")
        waitFor(el("holdings_list"))
        let g = el("group_property__manual entry"); scrollTo(g); waitFor(g).tap()
        let row = el("holding_row_NWRE.1"); scrollTo(row); waitFor(row).tap()
        waitFor(el("holding_detail")); scrollTo(el("act_values")); el("act_values").tap()
        waitFor(el("f_home")); XCTAssertEqual(value("f_home"), "475000")
    }

    func testAnOrdinaryPropertyLineHasNoLinkNote() {
        openHoldingsLine("1")
        XCTAssertFalse(el("f_linked_note").exists); XCTAssertFalse(el("f_basis_note").exists)
        XCTAssertEqual(value("f_home"), "350000"); XCTAssertEqual(value("f_opened"), "2020-01-01")
    }
}

