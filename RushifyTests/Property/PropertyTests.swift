import XCTest
@testable import Rushify

private func dec<T: Decodable>(_ s: String) -> T { try! JSONDecoder().decode(T.self, from: Data(s.utf8)) }
private func d(_ s: String) -> Decimal { Decimal(string: s)! }
private let gregorian = Calendar(identifier: .gregorian)
private let now = Date(timeIntervalSince1970: 1_796_800_000)       // December 2026

// MARK: Gate and models

final class PropertyGateTests: XCTestCase {
    func testMeDecodesTheFlagAndDefaultsToOff() {
        let on: Me = decodeFixture("property_me_real"); XCTAssertTrue(on.propertyBetaEnabled, "captured from the local server (demo user)")
        let off: Me = dec(#"{"id":1,"username":"a"}"#); XCTAssertFalse(off.propertyBetaEnabled)
        let junk: Me = dec(#"{"id":1,"username":"a","property_beta_enabled":"yes"}"#); XCTAssertFalse(junk.propertyBetaEnabled, "a mistyped flag never turns the feature on")
        let off2: Me = dec(#"{"id":1,"username":"a","property_beta_enabled":false}"#); XCTAssertFalse(off2.propertyBetaEnabled)
    }

    func testGateRuleFollowsTheServerFlagOnly() {
        XCTAssertTrue(PropertyAccess.isVisible(betaEnabled: true)); XCTAssertFalse(PropertyAccess.isVisible(betaEnabled: false))
    }

    func testMoreListShowsPropertyOnlyWhenEnabled() {
        XCTAssertTrue(MoreDest.visible(propertyBeta: true).contains(.property))
        XCTAssertFalse(MoreDest.visible(propertyBeta: false).contains(.property))
        XCTAssertEqual(MoreDest.visible(propertyBeta: false).count, MoreDest.allCases.count - 1)
        XCTAssertEqual(MoreDest.property.title, "Property")
    }

    func testSessionStoresTheFlagAndForgetsItOnLogoutAndServerChange() {
        let store = MemoryKeyValueStore(), secrets = MemoryKeyValueStore()
        let s = SessionManager(store: store, secrets: secrets)
        s.setServer("http://a:1"); s.saveLogin(token: "t", me: Me(id: 7, username: "u", propertyBetaEnabled: true))
        XCTAssertTrue(s.current.propertyBetaEnabled)
        XCTAssertTrue(SessionManager(store: store, secrets: secrets).current.propertyBetaEnabled, "survives a restart")
        s.logout(); XCTAssertFalse(s.current.propertyBetaEnabled); XCTAssertFalse(SessionManager(store: store, secrets: secrets).current.propertyBetaEnabled)
        s.saveLogin(token: "t", me: Me(id: 7, username: "u", propertyBetaEnabled: true)); s.setServer("http://b:2"); XCTAssertFalse(s.current.propertyBetaEnabled)
    }

    func testUpdateProfileChangesTheFlagForTheSameUserOnly() {
        let s = SessionManager(store: MemoryKeyValueStore(), secrets: MemoryKeyValueStore())
        s.setServer("http://a:1"); s.saveLogin(token: "t", me: Me(id: 7, username: "u"))
        XCTAssertFalse(s.current.propertyBetaEnabled)
        s.updateProfile(Me(id: 7, username: "u", propertyBetaEnabled: true)); XCTAssertTrue(s.current.propertyBetaEnabled)
        s.updateProfile(Me(id: 99, username: "other", propertyBetaEnabled: false)); XCTAssertTrue(s.current.propertyBetaEnabled, "another user's profile is ignored")
        s.updateProfile(Me(id: 7, username: "u", propertyBetaEnabled: false)); XCTAssertFalse(s.current.propertyBetaEnabled)
        s.expire(); s.updateProfile(Me(id: 7, username: "u", propertyBetaEnabled: true)); XCTAssertFalse(s.current.propertyBetaEnabled, "signed out: nothing changes")
    }

    func testRefreshProfileReadsMeAndKeepsTheStoredFlagOffline() async {
        let env = TestEnv()
        let stubs = SyncStubs()
        stubs.ok("GET", "/api/auth/me", #"{"id":7,"username":"TestUser","property_beta_enabled":true}"#)
        await env.repo.refreshProfile(); XCTAssertTrue(env.session.current.propertyBetaEnabled)
        stubs.ok("GET", "/api/auth/me", #"{"detail":"down"}"#, status: 500)
        await env.repo.refreshProfile(); XCTAssertTrue(env.session.current.propertyBetaEnabled, "a failed refresh keeps what is stored")
        stubs.ok("GET", "/api/auth/me", #"{"id":7,"username":"TestUser","property_beta_enabled":false}"#)
        await env.repo.refreshProfile(); XCTAssertFalse(env.session.current.propertyBetaEnabled)
    }
}

final class PropertyModelTests: XCTestCase {
    func testListDecodesTheServerPayload() {
        let l: PropertyList = decodeFixture("property_list")
        XCTAssertEqual(l.activePropertyId, "home-1"); XCTAssertEqual(l.properties.count, 1)
        let p = l.properties[0]
        XCTAssertEqual(p.name, "My Home"); XCTAssertEqual(p.postcode, "SW1A 2AA"); XCTAssertEqual(p.purchasePrice, 350000); XCTAssertEqual(p.purchaseDate, "2022-01")
        XCTAssertEqual(p.mortgageTermYears, 25); XCTAssertEqual(p.annualInterestRate, d("4.5")); XCTAssertEqual(p.monthlyOverpayment, 200); XCTAssertFalse(p.isInterestOnly)
        XCTAssertEqual(p.uprn, "10033555914"); XCTAssertNil(p.chimnieApiKey)
    }
    func testEmptyAndTolerantList() {
        let e: PropertyList = dec(#"{"active_property_id":null,"properties":[]}"#); XCTAssertNil(e.activePropertyId); XCTAssertTrue(e.properties.isEmpty)
        let t: PropertyList = dec(#"{"surprise":1,"properties":[{"id":"x","purchase_price":"250000.5","mortgage_term_years":"30"}]}"#)
        XCTAssertEqual(t.properties[0].purchasePrice, d("250000.5")); XCTAssertEqual(t.properties[0].mortgageTermYears, 30); XCTAssertEqual(t.properties[0].propertyType, "semi-detached")
        let none: PropertyList = dec("{}"); XCTAssertEqual(none, PropertyList())
    }
    func testCalculationDecodesEveryBlockOfTheRealEngineOutput() {
        let c: PropertyCalculation = decodeFixture("property_calculate")
        XCTAssertTrue(c.success); XCTAssertTrue(c.hasProperties); XCTAssertEqual(c.property?.id, "home-1")
        XCTAssertEqual(c.location?.district, "Westminster"); XCTAssertEqual(c.location?.region, "London"); XCTAssertEqual(c.hpiMeta?.latestMonth, "2026-09")
        let s = c.results!.summary
        XCTAssertEqual(s.currentValuation, 402535); XCTAssertEqual(s.currentMortgageBalance, d("267141.07")); XCTAssertEqual(s.currentEquity, d("135393.93"))
        XCTAssertEqual(s.currentLtv, d("66.36")); XCTAssertEqual(s.initialLtv, 90); XCTAssertEqual(s.monthsElapsed, 57); XCTAssertEqual(s.monthsRemaining, 243)
        XCTAssertEqual(s.totalMonthlyPayment, d("1950.87")); XCTAssertEqual(s.valuationSource, "HM Land Registry UK HPI")
        XCTAssertEqual(c.results!.breakdown.capitalGrowth, d("52535")); XCTAssertEqual(c.results!.breakdown.initialDeposit, 35000)
        XCTAssertEqual(c.results!.milestones.all.count, 5); XCTAssertEqual(c.results!.milestones.next?.threshold, 60); XCTAssertEqual(c.results!.milestones.next?.reductionNeededGbp, d("25620.07"))
        XCTAssertFalse(c.results!.timeSeries.isEmpty); XCTAssertFalse(c.results!.projections.isEmpty)
        XCTAssertEqual(c.results!.timeSeries.last?.date, "2026-09")
        XCTAssertTrue(c.salesRecord!.hasRecord); XCTAssertEqual(c.salesRecord!.salesHistory.count, 2); XCTAssertEqual(c.salesRecord!.capitalGrowthSinceLastSalePct, d("21.98"))
        XCTAssertEqual(c.portfolio.propertyCount, 1); XCTAssertEqual(c.portfolio.maxProperties, 3); XCTAssertEqual(c.portfolio.items.first?.name, "My Home"); XCTAssertEqual(c.portfolio.totalEquity, d("135393.93"))
    }
    func testCalculationWithNoHomesAndTolerance() {
        let c: PropertyCalculation = dec(#"{"success":true,"has_properties":false,"active_property_id":null,"property":null,"location":null,"hpi_meta":null,"sales_record":null,"results":null,"portfolio":{"property_count":0,"max_properties":3,"total_valuation":0,"total_mortgage":0,"total_equity":0,"portfolio_ltv":0,"items":[]}}"#)
        XCTAssertTrue(c.success); XCTAssertFalse(c.hasProperties); XCTAssertNil(c.property); XCTAssertNil(c.results); XCTAssertEqual(c.portfolio.items.count, 0)
        let e: PropertyCalculation = dec("{}"); XCTAssertEqual(e, PropertyCalculation()); XCTAssertEqual(e.portfolio.maxProperties, 3)
        let noSales: PropertyCalculation = dec(#"{"sales_record":{"has_record":false,"sales_history":[]}}"#); XCTAssertEqual(noSales.salesRecord?.hasRecord, false)
    }
    func testLookupDecodes() {
        let l: PropertyLookup = decodeFixture("property_lookup")
        XCTAssertTrue(l.success); XCTAssertEqual(l.postcode, "SW1A 2AA"); XCTAssertEqual(l.addresses.count, 2); XCTAssertEqual(l.uprns, ["10033555914", "100023336956"]); XCTAssertEqual(l.district, "Westminster")
        XCTAssertEqual(l.details["10 Downing Street London"]?.lastSoldPrice, 330000); XCTAssertEqual(l.details["10 Downing Street London"]?.tenure, "Freehold")
        XCTAssertNil(l.details["11 Downing Street London"]?.lastSoldPrice)
        let real: PropertyLookup = dec(#"{"success":true,"postcode":"SW1A 2AA","addresses":[],"property_details":{},"uprns":["10033555914"],"district_info":{"district":"Westminster","region":"London","uprn_count":2}}"#)
        XCTAssertTrue(real.addresses.isEmpty); XCTAssertEqual(real.uprns.count, 1)
        let bad: PropertyLookup = dec(#"{"success":false,"error":"Invalid UK postcode"}"#); XCTAssertFalse(bad.success); XCTAssertEqual(bad.error, "Invalid UK postcode")
    }
    func testSyncResultDecodes() {
        let r: PropertySyncResult = dec(#"{"success":true,"message":"Successfully synced My Home to your dashboard.","property_id":"home-1","valuation":402535.0,"mortgage_balance":267141.07,"net_equity":135393.93}"#)
        XCTAssertTrue(r.success); XCTAssertEqual(r.message, "Successfully synced My Home to your dashboard."); XCTAssertEqual(r.netEquity, d("135393.93"))
    }
}

// MARK: Validation, formatting

final class PropertyValidationTests: XCTestCase {
    func testPostcodeShapeMatchesTheServer() {
        for ok in ["SW1A 2AA", "sw1a2aa", " OX11 6GS ", "M1 1AE", "EC1A 1BB", "W1A 0AX", "B33 8TH", "GIR 0AA", "CR2 6XH", "DN55 1PT"] { XCTAssertTrue(PostcodeRules.isValid(ok), ok) }
        for bad in ["", "SW1A", "12345", "SW1A 2A", "SW1A 2AAA", "ABCDEF", "SW1A-2AA", "O X1 1", "SW1A 2A!"] { XCTAssertFalse(PostcodeRules.isValid(bad), bad) }
    }
    func testPostcodeFormatting() {
        XCTAssertEqual(PostcodeRules.formatted("ox116gs"), "OX11 6GS"); XCTAssertEqual(PostcodeRules.formatted("sw1a 2aa"), "SW1A 2AA"); XCTAssertEqual(PostcodeRules.compact(" sw1a 2aa "), "SW1A2AA")
        XCTAssertEqual(PostcodeRules.formatted("M11AE"), "M1 1AE")
    }

    private func valid() -> PropertyForm {
        var f = PropertyForm.blank(count: 0); f.postcode = "SW1A 2AA"; return f
    }
    func testDefaultsAreTheWebDefaults() {
        let f = PropertyForm.blank(count: 1)
        XCTAssertEqual(f.name, "Home 2"); XCTAssertEqual(f.price, "300000"); XCTAssertEqual(f.deposit, "60000"); XCTAssertEqual(f.rate, "4.5"); XCTAssertEqual(f.term, "25"); XCTAssertEqual(f.date, "2022-01")
        XCTAssertEqual(f.kind, .semiDetached); XCTAssertTrue(f.isNew)
    }
    func testAValidFormHasNoProblems() { XCTAssertTrue(valid().validate(now: now).isEmpty) }
    func testBlankFormNeedsAPostcode() {
        let e = PropertyForm.blank(count: 0).validate(now: now)
        XCTAssertEqual(Set(e.keys), [.postcode]); XCTAssertEqual(e[.postcode], "Enter the UK postcode.")
    }
    func testEveryFieldHasItsOwnLimit() {
        var f = valid(); f.name = "  "; XCTAssertNotNil(f.validate(now: now)[.name])
        f = valid(); f.name = String(repeating: "x", count: 61); XCTAssertNotNil(f.validate(now: now)[.name])
        f = valid(); f.postcode = "NOPE"; XCTAssertEqual(f.validate(now: now)[.postcode], "That is not a valid UK postcode.")
        f = valid(); f.price = "999"; XCTAssertEqual(f.validate(now: now)[.price], "Purchase price must be at least £1,000.")
        f = valid(); f.price = "1000"; f.deposit = "0"; XCTAssertTrue(f.validate(now: now).isEmpty, "boundaries are allowed")
        f = valid(); f.price = ""; XCTAssertNotNil(f.validate(now: now)[.price])
        f = valid(); f.price = "abc"; XCTAssertNotNil(f.validate(now: now)[.price])
        f = valid(); f.deposit = "-1"; XCTAssertEqual(f.validate(now: now)[.deposit], "Deposit cannot be negative.")
        f = valid(); f.deposit = "300001"; XCTAssertEqual(f.validate(now: now)[.deposit], "Deposit cannot be more than the purchase price.")
        f = valid(); f.deposit = "300000"; XCTAssertNil(f.validate(now: now)[.deposit])
        f = valid(); f.rate = "25.01"; XCTAssertNotNil(f.validate(now: now)[.rate]); f.rate = "25"; XCTAssertNil(f.validate(now: now)[.rate])
        f = valid(); f.rate = "-0.1"; XCTAssertNotNil(f.validate(now: now)[.rate]); f.rate = "0"; XCTAssertNil(f.validate(now: now)[.rate])
        f = valid(); f.term = "0"; XCTAssertEqual(f.validate(now: now)[.term], "Mortgage term must be 1 to 40 years."); f.term = "41"; XCTAssertNotNil(f.validate(now: now)[.term])
        f.term = "1"; XCTAssertNil(f.validate(now: now)[.term]); f.term = "40"; XCTAssertNil(f.validate(now: now)[.term]); f.term = "2.5"; XCTAssertNotNil(f.validate(now: now)[.term]); f.term = ""; XCTAssertNotNil(f.validate(now: now)[.term])
        f = valid(); f.overpayment = "-5"; XCTAssertNotNil(f.validate(now: now)[.overpayment]); f.overpayment = ""; XCTAssertNil(f.validate(now: now)[.overpayment]); f.overpayment = "x"; XCTAssertNotNil(f.validate(now: now)[.overpayment])
    }
    func testPurchaseDateRules() {
        func problem(_ s: String) -> String? { PropertyForm.dateProblem(s, now: now, calendar: gregorian) }
        for ok in ["2022-01", "1900-01", "2026-12", " 2020-06 "] { XCTAssertNil(problem(ok), ok) }
        for bad in ["", "2022", "2022-1", "22-01", "2022-13", "2022-00", "2022/01", "2022-01-15", "abcd-ef", "1899-12"] { XCTAssertEqual(problem(bad), PropertyForm.dateError, bad) }
        XCTAssertEqual(problem("2027-01"), "Purchase date cannot be in the future.")
        XCTAssertNil(problem("2026-12"), "the current month is allowed")
    }
    func testNumbersAcceptPoundsAndCommas() {
        XCTAssertEqual(PropertyNumbers.parse("£1,250.50"), d("1250.50")); XCTAssertEqual(PropertyNumbers.parse(" 300000 "), 300000); XCTAssertNil(PropertyNumbers.parse("")); XCTAssertNil(PropertyNumbers.parse("1.2.3")); XCTAssertNil(PropertyNumbers.parse("4.5abc")); XCTAssertNil(PropertyNumbers.parse("--5")); XCTAssertEqual(PropertyNumbers.parse(".5"), d("0.5")); XCTAssertEqual(PropertyNumbers.parse("7."), 7)
        XCTAssertEqual(PropertyNumbers.plain(350000), "350000"); XCTAssertEqual(PropertyNumbers.plain(d("4.5")), "4.5")
        var f = valid(); f.price = "£350,000"; f.deposit = "35,000"; XCTAssertTrue(f.validate(now: now).isEmpty)
    }

    func testCreatePayloadSendsNullIdAndTheServerFields() {
        var f = valid(); f.name = " My Home "; f.postcode = "sw1a2aa"; f.addressLine = "10 Downing Street"; f.uprn = "10033555914"; f.kind = .terraced
        f.price = "350000"; f.date = "2022-01"; f.deposit = "35000"; f.rate = "4.25"; f.term = "30"; f.overpayment = "150"; f.interestOnly = true
        let p = f.payload(now: now)!
        XCTAssertTrue(p["id"] is NSNull); XCTAssertEqual(p["name"] as? String, "My Home"); XCTAssertEqual(p["postcode"] as? String, "SW1A 2AA"); XCTAssertEqual(p["address_line"] as? String, "10 Downing Street")
        XCTAssertEqual(p["uprn"] as? String, "10033555914"); XCTAssertEqual(p["property_type"] as? String, "terraced"); XCTAssertEqual(p["purchase_price"] as? Double, 350000)
        XCTAssertEqual(p["purchase_date"] as? String, "2022-01"); XCTAssertEqual(p["deposit"] as? Double, 35000); XCTAssertEqual(p["mortgage_term_years"] as? Int, 30)
        XCTAssertEqual(p["annual_interest_rate"] as? Double, 4.25); XCTAssertEqual(p["monthly_overpayment"] as? Double, 150); XCTAssertEqual(p["is_interest_only"] as? Bool, true)
        XCTAssertNil(p["chimnie_api_key"])
        XCTAssertNoThrow(try JSONSerialization.data(withJSONObject: p))
    }
    func testEditPayloadKeepsTheIdAndTheStoredChimnieKeyAndEmptyUprnIsNull() {
        let item: PropertyItem = dec(#"{"id":"abc","name":"X","postcode":"M1 1AE","address_line":"","uprn":null,"property_type":"flat","purchase_price":180000,"purchase_date":"2023-03","deposit":18000,"mortgage_term_years":35,"annual_interest_rate":5.1,"monthly_overpayment":0,"is_interest_only":false,"chimnie_api_key":"k-123"}"#)
        let f = PropertyForm.editing(item); XCTAssertFalse(f.isNew); XCTAssertEqual(f.kind, .flat); XCTAssertEqual(f.price, "180000"); XCTAssertEqual(f.rate, "5.1")
        let p = f.payload(now: now)!
        XCTAssertEqual(p["id"] as? String, "abc"); XCTAssertTrue(p["uprn"] is NSNull); XCTAssertEqual(p["chimnie_api_key"] as? String, "k-123", "an edit must not wipe the key the web stored")
    }
    func testInvalidFormHasNoPayload() { var f = valid(); f.term = "99"; XCTAssertNil(f.payload(now: now)) }

    func testAutoFillFromLandRegistry() {
        var f = valid()
        f.autoFill(from: PropertyLookupDetail(address: "x", lastSoldPrice: 330000, lastSoldDate: "2021-12-15", propertyType: "terraced", tenure: "Freehold"))
        XCTAssertEqual(f.price, "330000"); XCTAssertEqual(f.deposit, "66000", "20% deposit"); XCTAssertEqual(f.date, "2021-12"); XCTAssertEqual(f.kind, .terraced)
        var g = valid(); g.autoFill(from: PropertyLookupDetail(address: "x", lastSoldPrice: 333333, lastSoldDate: nil, propertyType: "flat-maisonette", tenure: nil))
        XCTAssertEqual(g.deposit, "66667", "rounded to whole pounds"); XCTAssertEqual(g.date, "2022-01", "no date keeps the typed one"); XCTAssertEqual(g.kind, .flat)
        XCTAssertEqual(PropertyKind.from(landRegistry: "detached"), .detached); XCTAssertEqual(PropertyKind.from(landRegistry: "semi-detached"), .semiDetached); XCTAssertNil(PropertyKind.from(landRegistry: "other")); XCTAssertNil(PropertyKind.from(landRegistry: nil))
    }
    func testThreeHomeCap() {
        XCTAssertTrue(PropertyLimits.canAdd(count: 0)); XCTAssertTrue(PropertyLimits.canAdd(count: 2)); XCTAssertFalse(PropertyLimits.canAdd(count: 3)); XCTAssertFalse(PropertyLimits.canAdd(count: 4))
        XCTAssertEqual(PropertyLimits.capMessage, "Maximum 3 homes reached. Delete a home to add another.")
    }
}

final class PropertyFormattingTests: XCTestCase {
    func testMoneyAndPercentLikeTheWeb() {
        XCTAssertEqual(PropertyFmt.gbp(350000), "£350,000"); XCTAssertEqual(PropertyFmt.gbp(d("402535.4")), "£402,535"); XCTAssertEqual(PropertyFmt.gbp(nil), "£0"); XCTAssertEqual(PropertyFmt.gbp(-72625), "-£72,625")
        XCTAssertEqual(PropertyFmt.signedGbp(75635), "+£75,635"); XCTAssertEqual(PropertyFmt.signedGbp(-5), "-£5"); XCTAssertEqual(PropertyFmt.signedGbp(0), "+£0")
        XCTAssertEqual(PropertyFmt.pct(d("66.36")), "66.4%"); XCTAssertEqual(PropertyFmt.pct(nil), "0.0%"); XCTAssertEqual(PropertyFmt.signedPct(d("21.61")), "+21.6%"); XCTAssertEqual(PropertyFmt.signedPct(d("-3")), "-3.0%")
    }
    func testDates() {
        XCTAssertEqual(PropertyFmt.yearMonth("2026-09"), "Sep 2026"); XCTAssertEqual(PropertyFmt.yearMonth("N/A"), "N/A"); XCTAssertEqual(PropertyFmt.yearMonth(nil), "N/A"); XCTAssertEqual(PropertyFmt.yearMonth("junk"), "junk")
        XCTAssertEqual(PropertyFmt.date("2021-12-15"), "15 Dec 2021"); XCTAssertEqual(PropertyFmt.date("2021-12-15T00:00:00"), "15 Dec 2021"); XCTAssertEqual(PropertyFmt.date(nil), "--/--/----"); XCTAssertEqual(PropertyFmt.date(""), "--/--/----")
    }
    func testLtvTiersMilestonesAndHeadline() {
        XCTAssertEqual(PropertyFmt.ltvTier(60), "Prime Tier (< 60%)"); XCTAssertEqual(PropertyFmt.ltvTier(d("60.1")), "Competitive Tier (60-75%)"); XCTAssertEqual(PropertyFmt.ltvTier(75), "Competitive Tier (60-75%)"); XCTAssertEqual(PropertyFmt.ltvTier(d("75.01")), "Standard Tier")
        let m = LtvMilestone(threshold: 75, name: "75% LTV", achieved: false)
        XCTAssertTrue(PropertyFmt.isAchieved(m, currentLtv: 75), "at the threshold counts as achieved"); XCTAssertFalse(PropertyFmt.isAchieved(m, currentLtv: d("75.01")))
        let c: PropertyCalculation = decodeFixture("property_calculate")
        XCTAssertEqual(PropertyFmt.headline(c.property!, c.location), "My Home: 10 Downing Street London, SW1A 2AA • London")
        var p = c.property!; p.addressLine = ""; XCTAssertEqual(PropertyFmt.headline(p, c.location), "My Home: Westminster, SW1A 2AA • London")
        XCTAssertEqual(PropertyFmt.termElapsed(c.results!.summary), "57 mos (4.8 yrs) • 243 mos left")
        XCTAssertEqual(PropertyKind.label(for: "terraced"), "Terraced House"); XCTAssertEqual(PropertyKind.label(for: "weird"), "Weird")
    }
    func testBreakdownBarWidths() {
        let b = PropertyBreakdown(capitalGrowth: 50, principalReduction: 25, initialDeposit: 25, interestPaid: 0)
        XCTAssertEqual(PropertyBreakdownMath.fractions(b, interest: 100), [0.25, 0.125, 0.125, 0.5])
        XCTAssertEqual(PropertyBreakdownMath.fractions(PropertyBreakdown(), interest: nil), [0, 0, 0, 0], "nothing yet: no division by zero")
        XCTAssertEqual(PropertyBreakdownMath.fractions(PropertyBreakdown(capitalGrowth: -10, principalReduction: 10), interest: 0), [0, 1, 0, 0], "a falling market never gives a negative bar")
    }
}

// MARK: Overpayment simulator and chart data

final class OverpaymentSimTests: XCTestCase {
    private let calc: PropertyCalculation = decodeFixture("property_calculate")

    func testNoOverpaymentMeansNoSavingAndTheSameEndDate() {
        let s = OverpaymentSim.run(balance: 200_000, valuation: 300_000, annualRate: 4.5, basePayment: 1500, interestOnly: false, lastDate: "2026-09", overpayment: 0)
        XCTAssertEqual(s.monthsSaved, 0); XCTAssertEqual(s.interestSaved, 0, accuracy: 0.001); XCTAssertEqual(s.standardPayoffDate, s.overpaidPayoffDate); XCTAssertEqual(s.status, "Standard Schedule")
    }
    func testOverpayingShortensTheTermAndSavesInterest() {
        let s = OverpaymentSim.run(balance: 200_000, valuation: 300_000, annualRate: 4.5, basePayment: 1500, interestOnly: false, lastDate: "2026-09", overpayment: 500)
        XCTAssertGreaterThan(s.monthsSaved, 0); XCTAssertGreaterThan(s.interestSaved, 0); XCTAssertLessThan(s.overpaidMonths, s.standardMonths)
        XCTAssertEqual(s.yearsSaved * 12 + s.remainingMonthsSaved, s.monthsSaved)
        XCTAssertTrue(s.status.hasPrefix("Debt-Free")); XCTAssertTrue(s.status.hasSuffix("Yrs Earlier"))
        XCTAssertEqual(s.timeShaved, "\(s.yearsSaved) yrs \(s.remainingMonthsSaved) mos")
        XCTAssertNotEqual(s.overpaidPayoffDate, "N/A")
    }
    func testBiggerOverpaymentSavesMore() {
        func run(_ o: Double) -> OverpaymentSim { .run(balance: 250_000, valuation: 350_000, annualRate: 5, basePayment: 1600, interestOnly: false, lastDate: "2026-01", overpayment: o) }
        let a = run(50), b = run(100), c = run(200), e = run(500)
        XCTAssertLessThan(a.monthsSaved, b.monthsSaved); XCTAssertLessThan(b.monthsSaved, c.monthsSaved); XCTAssertLessThan(c.monthsSaved, e.monthsSaved)
        XCTAssertLessThan(a.interestSaved, e.interestSaved)
    }
    func testAZeroBalanceIsAlreadyFree() {
        let s = OverpaymentSim.run(balance: 0, valuation: 300_000, annualRate: 4.5, basePayment: 1500, interestOnly: false, lastDate: "2026-09", overpayment: 200)
        XCTAssertEqual(s.monthsSaved, 0); XCTAssertEqual(s.interestSaved, 0)
    }
    func testPayoffDatesAdvanceFromTheLastHistoryMonth() {
        let s = OverpaymentSim.run(balance: 1000, valuation: 300_000, annualRate: 0, basePayment: 500, interestOnly: false, lastDate: "2026-12", overpayment: 0)
        XCTAssertEqual(s.standardPayoffDate, "2027-02"); XCTAssertEqual(s.standardMonths, 2)
        XCTAssertEqual(s.timeline.first?.date, "2027-01", "December rolls into the next year")
    }
    func testInterestOnlyOnlyOverpaymentsReduceTheBalance() {
        let none = OverpaymentSim.run(balance: 100_000, valuation: 200_000, annualRate: 4, basePayment: 333.33, interestOnly: true, lastDate: "2026-09", overpayment: 0)
        XCTAssertEqual(none.standardMonths, 480, "interest-only never pays off by itself"); XCTAssertEqual(none.monthsSaved, 0)
        let over = OverpaymentSim.run(balance: 100_000, valuation: 200_000, annualRate: 4, basePayment: 333.33, interestOnly: true, lastDate: "2026-09", overpayment: 1000)
        XCTAssertLessThan(over.overpaidMonths, 480); XCTAssertGreaterThan(over.monthsSaved, 0)
    }
    func testTimelineIsThinnedForTheChart() {
        let s = OverpaymentSim.run(balance: 400_000, valuation: 500_000, annualRate: 4.5, basePayment: 1800, interestOnly: false, lastDate: "2026-09", overpayment: 0)
        XCTAssertLessThanOrEqual(s.timeline.count, 160, "at most 480 months, every third one"); XCTAssertGreaterThan(s.timeline.count, 20)
        XCTAssertEqual(s.timeline.first?.date, "2026-10")
    }
    func testRunsFromACalculationAndUsesTheHomesOwnRate() {
        let s = OverpaymentSim.run(calc, overpayment: 200)!
        XCTAssertGreaterThan(s.monthsSaved, 0); XCTAssertGreaterThan(s.interestSaved, 1000)
        XCTAssertNil(OverpaymentSim.run(PropertyCalculation(), overpayment: 200))
        let noOver = OverpaymentSim.run(calc, overpayment: -50)!; XCTAssertEqual(noOver.monthsSaved, 0, "negative input counts as zero")
    }
    func testChartDataForEachMode() {
        let r = calc.results!
        let h = PropertyChartData.make(mode: .historical, results: r, sim: nil, overpayment: 200)
        XCTAssertEqual(h.series.map(\.name), ["Net Home Equity", "Property Valuation", "Mortgage Balance"]); XCTAssertEqual(h.labels.count, r.timeSeries.count); XCTAssertFalse(h.series[1].dashed)
        XCTAssertEqual(h.labels.last, "Sep 2026"); XCTAssertEqual(h.series[0].values.last!, 135393.93, accuracy: 0.01)
        let p = PropertyChartData.make(mode: .projection, results: r, sim: nil, overpayment: 200)
        XCTAssertEqual(p.labels.count, r.projections.count); XCTAssertTrue(p.series[1].dashed && p.series[2].dashed && !p.series[0].dashed)
        let sim = OverpaymentSim.run(calc, overpayment: 200)
        let o = PropertyChartData.make(mode: .overpayment, results: r, sim: sim, overpayment: 200)
        XCTAssertEqual(o.series.count, 5); XCTAssertEqual(o.series[0].name, "Accelerated Equity (+£200/mo)"); XCTAssertEqual(o.labels.count, sim!.timeline.count)
        XCTAssertEqual(PropertyChartMode.allCases.map(\.title), ["Historical", "Forecast", "Overpayment"])
        XCTAssertEqual(PropertyChartMode.projection.heading, "5-Year Future Projection at +3% p.a.")
    }
}

// MARK: Messages

final class PropertyMessageTests: XCTestCase {
    func testForbiddenAndRateLimitAreToldApart() {
        XCTAssertEqual(PropertyMessages.kind(ApiError.locked(PropertyMessages.notEnabled)), .forbidden)
        XCTAssertEqual(PropertyMessages.kind(ApiError.rateLimited("slow", retryAfter: 5)), .rateLimited)
        XCTAssertEqual(PropertyMessages.kind(ApiError.server(500, "x")), .other); XCTAssertEqual(PropertyMessages.kind(URLError(.timedOut)), .other)
        XCTAssertEqual(PropertyMessages.text(ApiError.locked("")), PropertyMessages.notEnabled)
        XCTAssertEqual(PropertyMessages.text(ApiError.network("No internet connection")), "No internet connection")
    }
    func testLookupTexts() {
        var l = PropertyLookup(); XCTAssertEqual(PropertyMessages.lookupResultText(l), "Lookup failed.")
        l.error = "Invalid UK postcode"; XCTAssertEqual(PropertyMessages.lookupResultText(l), "Invalid UK postcode")
        l = PropertyLookup(success: true, postcode: "NF1 1NF"); XCTAssertEqual(PropertyMessages.lookupResultText(l), "No addresses found for NF1 1NF. You can still type the address.")
        l.uprns = ["1", "2"]; XCTAssertEqual(PropertyMessages.lookupResultText(l), "No registered addresses found, but 2 UPRNs matched this postcode.")
        l.addresses = ["a"]; XCTAssertEqual(PropertyMessages.lookupResultText(l), "1 address found.")
        l.addresses = ["a", "b"]; XCTAssertEqual(PropertyMessages.lookupResultText(l), "2 addresses found.")
        XCTAssertEqual(PropertyMessages.removeTitle("My Home"), "Remove \"My Home\"?"); XCTAssertEqual(PropertyMessages.removeTitle(""), "Remove \"this property\"?")
    }
    func testServerErrorsMapToTheRightStates() {
        XCTAssertEqual(ApiErrors.map(status: 403, body: json(#"{"detail":"Property Beta is not enabled for your account."}"#), hadAuth: true, path: "/property"), .locked("Property Beta is not enabled for your account."))
        XCTAssertEqual(ApiErrors.map(status: 429, body: json(#"{"detail":"Too many lookups. Please slow down."}"#), hadAuth: true, path: "/property/lookup/SW1A2AA", retryAfter: 30), .rateLimited("Too many lookups. Please slow down.", retryAfter: 30))
        XCTAssertEqual(ApiErrors.map(status: 422, body: json(#"{"detail":"Invalid UK postcode"}"#), hadAuth: true, path: "/property/lookup/X"), .server(422, "Invalid UK postcode"))
        XCTAssertEqual(ApiErrors.map(status: 400, body: json(#"{"detail":"Maximum limit of 3 properties reached. Remove one."}"#), hadAuth: true, path: "/property"), .server(400, "Maximum limit of 3 properties reached. Remove one."))
    }
}

// MARK: Repository and view model against a stubbed server

@MainActor
final class PropertyViewModelTests: XCTestCase {
    var env: TestEnv!; var stubs: SyncStubs!
    override func setUp() async throws { env = TestEnv(); stubs = SyncStubs() }

    private func text(_ n: String) -> String { String(decoding: fixture(n), as: UTF8.self) }
    private func route(list: String? = nil, calc: String? = nil) {
        stubs.ok("GET", "/api/property", list ?? text("property_list"))
        stubs.ok("POST", "/api/property/calculate", calc ?? text("property_calculate"))
    }
    private func loaded(_ vm: PropertyViewModel? = nil) async -> PropertyViewModel {
        let v = vm ?? PropertyViewModel(repo: env.repo); v.load()
        await syncWait("property phase") { v.phase != .loading }
        return v
    }

    func testLoadFetchesTheListThenTheActiveHomesFigures() async {
        route(); let vm = await loaded()
        XCTAssertEqual(vm.phase, .ready); XCTAssertEqual(vm.calc?.property?.id, "home-1"); XCTAssertEqual(vm.list.properties.count, 1)
        XCTAssertEqual(stubs.count("GET", "/api/property"), 1); XCTAssertEqual(stubs.count("POST", "/api/property/calculate"), 1)
        XCTAssertEqual(stubs.bodyJSON("POST", "/api/property/calculate")?["property_id"] as? String, "home-1")
        XCTAssertEqual(vm.overpayment, 200, "starts from the home's own overpayment"); XCTAssertTrue(vm.canAddHome)
        XCTAssertNotNil(vm.sim)
        XCTAssertEqual(stubs.requests("GET", "/api/property").first?.value(forHTTPHeaderField: "Authorization"), "Bearer jwt-token")
    }
    func testNoHomesShowsTheEmptyStateWithoutCalculating() async {
        route(list: #"{"active_property_id":null,"properties":[]}"#); let vm = await loaded()
        XCTAssertEqual(vm.phase, .empty); XCTAssertNil(vm.calc); XCTAssertEqual(stubs.count("POST", "/api/property/calculate"), 0)
    }
    func testNotEnabledShowsTheForbiddenState() async {
        stubs.ok("GET", "/api/property", #"{"detail":"Property Beta is not enabled for your account."}"#, status: 403)
        let vm = await loaded(); XCTAssertEqual(vm.phase, .forbidden("Property Beta is not enabled for your account."))
        XCTAssertEqual(stubs.count("POST", "/api/property/calculate"), 0)
    }
    func testServerFailureShowsTheErrorStateAndRetryRecovers() async {
        stubs.ok("GET", "/api/property", #"{"detail":"boom"}"#, status: 500)
        let vm = await loaded(); XCTAssertEqual(vm.phase, .failed("boom"))
        route(); await vm.refresh(); XCTAssertEqual(vm.phase, .ready)
    }
    func testAFailedCalculationKeepsTheSavedCopyOnScreen() async {
        route(); let first = await loaded(); XCTAssertEqual(first.phase, .ready)
        // a new screen: the saved figures show first, then the refresh fails and says so
        stubs.ok("POST", "/api/property/calculate", #"{"detail":"Land Registry unavailable"}"#, status: 502)
        let vm = PropertyViewModel(repo: env.repo); vm.load()
        await syncWait("stale banner") { vm.staleError != nil }
        XCTAssertEqual(vm.phase, .ready); XCTAssertNotNil(vm.calc, "saved figures stay"); XCTAssertEqual(vm.staleError, "Land Registry unavailable")
    }
    func testAFailedCalculationWithNothingSavedIsAnError() async {
        stubs.ok("GET", "/api/property", text("property_list")); stubs.ok("POST", "/api/property/calculate", #"{"detail":"down"}"#, status: 502)
        let vm = await loaded(); XCTAssertEqual(vm.phase, .failed("down"))
    }
    func testSwitchingHomeSetsActiveThenReloads() async {
        route(); let vm = await loaded()
        stubs.ok("POST", "/api/property/active", #"{"success":true,"active_property_id":"home-2"}"#)
        vm.portfolioMode = true
        await vm.switchHome("home-2")
        XCTAssertEqual(stubs.bodyJSON("POST", "/api/property/active")?["active_property_id"] as? String, "home-2"); XCTAssertFalse(vm.portfolioMode)
        XCTAssertEqual(stubs.count("POST", "/api/property/calculate"), 2)
    }
    func testASwitchThatFailsShowsANotice() async {
        route(); let vm = await loaded()
        stubs.ok("POST", "/api/property/active", #"{"detail":"nope"}"#, status: 500)
        await vm.switchHome("home-2"); XCTAssertEqual(vm.notice, "Could not switch home: nope"); vm.dismissNotice(); XCTAssertNil(vm.notice)
    }
    func testSavingSendsTheFormAndReloads() async {
        route(); let vm = await loaded()
        stubs.ok("POST", "/api/property", text("property_list"))
        var f = PropertyForm.editing(vm.list.properties[0]); f.name = "Renamed"; f.rate = "3.9"
        let err = await vm.save(f)
        XCTAssertNil(err)
        let body = stubs.bodyJSON("POST", "/api/property")!
        XCTAssertEqual(body["id"] as? String, "home-1"); XCTAssertEqual(body["name"] as? String, "Renamed"); XCTAssertEqual(body["annual_interest_rate"] as? Double, 3.9)
        XCTAssertEqual(stubs.count("POST", "/api/property/calculate"), 2, "figures reload after a save")
    }
    func testSavingAnInvalidFormNeverReachesTheServer() async {
        route(); let vm = await loaded()
        var f = PropertyForm.blank(count: 1); f.postcode = "BAD"
        let err = await vm.save(f); XCTAssertEqual(err, "Fix the highlighted fields first."); XCTAssertEqual(stubs.count("POST", "/api/property"), 0)
    }
    func testTheServerRefusingAFourthHomeIsShown() async {
        route(); let vm = await loaded()
        stubs.ok("POST", "/api/property", #"{"detail":"Maximum limit of 3 properties reached. Remove one before adding another."}"#, status: 400)
        var f = PropertyForm.blank(count: 3); f.postcode = "SW1A 2AA"
        let err = await vm.save(f); XCTAssertEqual(err, "Failed to save property: Maximum limit of 3 properties reached. Remove one before adding another.")
    }
    func testRemoveDeletesAndReloads() async {
        route(); let vm = await loaded()
        stubs.ok("DELETE", "/api/property/home-1", #"{"active_property_id":null,"properties":[]}"#)
        stubs.ok("GET", "/api/property", #"{"active_property_id":null,"properties":[]}"#)
        let err = await vm.remove("home-1"); XCTAssertNil(err)
        XCTAssertEqual(stubs.count("DELETE", "/api/property/home-1"), 1); XCTAssertEqual(vm.phase, .empty); XCTAssertNil(vm.calc)
    }
    func testAFailedRemoveShowsANotice() async {
        route(); let vm = await loaded()
        stubs.ok("DELETE", "/api/property/home-1", #"{"detail":"Property not found"}"#, status: 404)
        let err = await vm.remove("home-1"); XCTAssertEqual(err, "Failed to remove property: Property not found"); XCTAssertEqual(vm.phase, .ready)
    }
    func testSyncToDashboardReportsTheServerMessageAndRefreshesHome() async {
        route(); let vm = await loaded()
        stubs.ok("POST", "/api/property/home-1/sync-dashboard", #"{"success":true,"message":"Successfully synced My Home to your dashboard.","property_id":"home-1","valuation":1,"mortgage_balance":1,"net_equity":1}"#)
        let before = env.repo.events.version
        await vm.syncToDashboard()
        XCTAssertEqual(vm.dashboardSync, PropertyViewModel.DashboardSync(syncing: false, message: "Successfully synced My Home to your dashboard.", failed: false))
        await syncWait("home reload event") { self.env.repo.events.version > before }
    }
    func testSyncToDashboardFailureIsShown() async {
        route(); let vm = await loaded()
        stubs.ok("POST", "/api/property/home-1/sync-dashboard", #"{"detail":"Property not found"}"#, status: 404)
        await vm.syncToDashboard(); XCTAssertTrue(vm.dashboardSync.failed); XCTAssertEqual(vm.dashboardSync.message, "Failed to sync to dashboard: Property not found")
    }
    func testOverpaymentInputNeverGoesNegative() async {
        route(); let vm = await loaded(); vm.setOverpayment(-20); XCTAssertEqual(vm.overpayment, 0); vm.setOverpayment(500); XCTAssertEqual(vm.overpayment, 500)
        XCTAssertGreaterThan(vm.sim!.interestSaved, 0)
    }

    func testPostcodeLookupSuccessInvalidAndRateLimited() async {
        route(); let vm = await loaded()
        stubs.ok("GET", "/api/property/lookup/SW1A2AA", text("property_lookup"))
        await vm.findAddresses("sw1a 2aa")
        XCTAssertEqual(vm.lookup.result?.addresses.count, 2); XCTAssertFalse(vm.lookup.failed); XCTAssertEqual(vm.lookup.message, "2 addresses found.")
        XCTAssertEqual(stubs.count("GET", "/api/property/lookup/SW1A2AA"), 1, "the postcode is sent without spaces, upper case")
        await vm.findAddresses("nope"); XCTAssertTrue(vm.lookup.failed); XCTAssertEqual(vm.lookup.message, "That is not a valid UK postcode."); XCTAssertNil(vm.lookup.result)
        await vm.findAddresses("  "); XCTAssertEqual(vm.lookup.message, "Enter a postcode first.")
        XCTAssertEqual(stubs.count("GET", "/api/property/lookup/NOPE"), 0, "an invalid postcode is not sent")
        stubs.ok("GET", "/api/property/lookup/RL11RL", #"{"detail":"Too many lookups. Please slow down."}"#, status: 429)
        await vm.findAddresses("RL1 1RL"); XCTAssertTrue(vm.lookup.failed); XCTAssertEqual(vm.lookup.message, "Too many lookups. Please slow down.")
        stubs.ok("GET", "/api/property/lookup/NF11NF", #"{"success":true,"postcode":"NF1 1NF","addresses":[],"property_details":{},"uprns":[],"district_info":null}"#)
        await vm.findAddresses("NF1 1NF"); XCTAssertEqual(vm.lookup.message, "No addresses found for NF1 1NF. You can still type the address.")
        stubs.ok("GET", "/api/property/lookup/ZZ99ZZ", #"{"success":false,"error":"Postcode 'ZZ99ZZ' not found in UK database"}"#)
        await vm.findAddresses("ZZ9 9ZZ"); XCTAssertTrue(vm.lookup.failed); vm.resetLookup(); XCTAssertEqual(vm.lookup, PropertyLookupUi())
    }
    func testUnprocessablePostcodeFromTheServerIsShown() async {
        route(); let vm = await loaded()
        stubs.ok("GET", "/api/property/lookup/AA11AA", #"{"detail":"Invalid UK postcode"}"#, status: 422)
        await vm.findAddresses("AA1 1AA"); XCTAssertEqual(vm.lookup.message, "Invalid UK postcode"); XCTAssertTrue(vm.lookup.failed)
    }
}


final class PropertyAddressFilterTests: XCTestCase {
    private let streets = (1...9).map { "\($0) High Street Manchester" }

    func testEmptyQueryShowsTheFirstSixAndCountsAllNine() {
        let r = PropertyAddressFilter.filter(streets, query: "")
        XCTAssertEqual(r.visible.map(\.index), [0, 1, 2, 3, 4, 5]); XCTAssertEqual(r.total, 9); XCTAssertEqual(r.hiddenCount, 3)
    }
    func testWhitespaceOnlyQueryIsTheSameAsEmpty() {
        XCTAssertEqual(PropertyAddressFilter.filter(streets, query: "   "), PropertyAddressFilter.filter(streets, query: ""))
    }
    func testMatchingIsCaseInsensitiveAndKeepsTheOriginalIndex() {
        let r = PropertyAddressFilter.filter(streets, query: "7 HIGH")
        XCTAssertEqual(r.visible, [PropertyAddressFilter.Match(index: 6, text: "7 High Street Manchester")]); XCTAssertEqual(r.hiddenCount, 0)
    }
    func testEveryTokenMustMatchInAnyOrder() {
        let a = ["Flat 2, 10 Downing Street London", "Flat 3, 10 Downing Street London", "10 Downing Street London"]
        XCTAssertEqual(PropertyAddressFilter.filter(a, query: "downing flat 3").visible.map(\.index), [1])
        XCTAssertEqual(PropertyAddressFilter.filter(a, query: "flat,10").visible.map(\.index), [0, 1])
    }
    func testNoMatchGivesAnEmptyList() {
        let r = PropertyAddressFilter.filter(streets, query: "zzz")
        XCTAssertTrue(r.visible.isEmpty); XCTAssertEqual(r.total, 0)
    }
    func testNumberTokenDoesNotMatchInsideAnotherNumberOnlyBySubstring() {
        // "1" is a substring of "10", so a short query can match more than expected; the list is capped and the hint says so.
        let many = (1...20).map { "\($0) Elm Road" }
        let r = PropertyAddressFilter.filter(many, query: "1")
        XCTAssertEqual(r.visible.count, PropertyAddressFilter.pageSize); XCTAssertGreaterThan(r.total, PropertyAddressFilter.pageSize)
    }
    func testLimitIsRespected() {
        XCTAssertEqual(PropertyAddressFilter.filter(streets, query: "", limit: 2).visible.count, 2)
        XCTAssertTrue(PropertyAddressFilter.filter(streets, query: "", limit: 0).visible.isEmpty)
    }
    func testEmptyAddressListIsEmpty() {
        let r = PropertyAddressFilter.filter([], query: "x"); XCTAssertTrue(r.visible.isEmpty); XCTAssertEqual(r.total, 0)
    }
}

// MARK: Your own valuation (valuation_override)

private func jsonObject(_ name: String) -> [String: Any] { (try! JSONSerialization.jsonObject(with: fixture(name))) as! [String: Any] }

final class PropertyValuationModelTests: XCTestCase {
    func testServerKeysTheAppDoesNotModelStayEmpty() {
        let listed = (jsonObject("property_list")["properties"] as! [[String: Any]])[0]
        let listedOwn = (jsonObject("property_list_own_valuation")["properties"] as! [[String: Any]])[0]
        let calcHome = jsonObject("property_calculate")["property"] as! [String: Any]
        let calcOwnHome = jsonObject("property_calculate_own_valuation")["property"] as! [String: Any]
        for (name, home) in [("list", listed), ("list own", listedOwn), ("calculate", calcHome), ("calculate own", calcOwnHome)] {
            XCTAssertEqual(Set(home.keys).subtracting(PropertyItem.modelledKeys), [], "\(name): keys the server sends that the app does not model")
            XCTAssertTrue(home.keys.contains("valuation_override") && home.keys.contains("valuation_override_at"), "\(name): the fixture carries the new keys")
        }
    }
    func testListDecodesNullAndSetValuation() {
        let none: PropertyList = decodeFixture("property_list")
        XCTAssertNil(none.properties[0].valuationOverride); XCTAssertNil(none.properties[0].valuationOverrideAt)
        let own: PropertyList = decodeFixture("property_list_own_valuation")
        XCTAssertEqual(own.properties[0].valuationOverride, 475000); XCTAssertEqual(own.properties[0].valuationOverrideAt, "2026-12-09T18:30:00+00:00")
    }
    func testCalculateDecodesTheSourceAndTheHomesOwnFigure() {
        let hpi: PropertyCalculation = decodeFixture("property_calculate")
        XCTAssertNil(hpi.property?.valuationOverride); XCTAssertEqual(hpi.results?.summary.valuationSource, PropertyValuation.hpiSource)
        XCTAssertFalse(PropertyValuation.isUserSource(hpi.results?.summary.valuationSource))
        let own: PropertyCalculation = decodeFixture("property_calculate_own_valuation")
        XCTAssertEqual(own.property?.valuationOverride, 475000); XCTAssertEqual(own.results?.summary.valuationSource, "Your valuation")
        XCTAssertTrue(PropertyValuation.isUserSource(own.results?.summary.valuationSource))
        XCTAssertEqual(own.results?.summary.currentValuation, 475000); XCTAssertEqual(own.results?.summary.currentEquity, d("207858.93")); XCTAssertEqual(own.results?.summary.currentLtv, d("56.24"))
    }
    func testTolerantAboutTheNewKeys() {
        let missing: PropertyItem = dec(#"{"id":"x"}"#); XCTAssertNil(missing.valuationOverride)                       // an older server
        let text: PropertyItem = dec(#"{"id":"x","valuation_override":"500000.50","valuation_override_at":"2026-12-09T10:00:00"}"#); XCTAssertEqual(text.valuationOverride, d("500000.50"))
        let junk: PropertyItem = dec(#"{"id":"x","valuation_override":"abc","valuation_override_at":5}"#); XCTAssertNil(junk.valuationOverride); XCTAssertNil(junk.valuationOverrideAt)
        let null: PropertyItem = dec(#"{"id":"x","valuation_override":null,"valuation_override_at":null}"#); XCTAssertNil(null.valuationOverride)
    }
}

final class PropertyValuationFormTests: XCTestCase {
    private func valid() -> PropertyForm { var f = PropertyForm.blank(count: 0); f.postcode = "SW1A 2AA"; return f }

    func testEmptyByDefaultAndForAHomeWithoutOwnFigure() {
        XCTAssertEqual(PropertyForm.blank(count: 0).valuation, "")
        let none: PropertyList = decodeFixture("property_list"); XCTAssertEqual(PropertyForm.editing(none.properties[0]).valuation, "")
        let own: PropertyList = decodeFixture("property_list_own_valuation"); XCTAssertEqual(PropertyForm.editing(own.properties[0]).valuation, "475000", "reopening shows the saved figure")
        var p = none.properties[0]; p.valuationOverride = 0; XCTAssertEqual(PropertyForm.editing(p).valuation, "", "a zero is never shown as a figure")
    }
    func testValidation() {
        var f = valid()
        for ok in ["", "  ", "475000", "£475,000", "1", "0.01", "1000000000", " 475000.50 "] { f.valuation = ok; XCTAssertNil(f.validate(now: now)[.valuation], "'\(ok)'") }
        for bad in ["0", "0.00", "-5", "abc", "12abc", "1.2.3", "--4", "£", "1e5"] { f.valuation = bad; XCTAssertEqual(f.validate(now: now)[.valuation], PropertyValuation.invalid, "'\(bad)'") }
        f.valuation = "1000000001"; XCTAssertEqual(f.validate(now: now)[.valuation], PropertyValuation.tooLarge)
        XCTAssertEqual(PropertyValuation.invalid, "Current valuation must be a positive amount, or leave it empty to use the area estimate.")
    }
    func testAnInvalidValuationBlocksThePayload() {
        var f = valid(); f.valuation = "0"; XCTAssertNil(f.payload(now: now), "nothing is sent"); f.valuation = "abc"; XCTAssertNil(f.payload(now: now))
        XCTAssertEqual(Set(f.validate(now: now).keys), [.valuation], "only the valuation is flagged")
    }
    func testPayloadAlwaysCarriesTheKeyANumberOrNull() {
        var f = valid(); f.valuation = ""
        var p = f.payload(now: now)!; XCTAssertTrue(p.keys.contains("valuation_override"), "never omitted"); XCTAssertTrue(p["valuation_override"] is NSNull, "empty clears it")
        f.valuation = "   "; p = f.payload(now: now)!; XCTAssertTrue(p["valuation_override"] is NSNull)
        f.valuation = "475000"; p = f.payload(now: now)!; XCTAssertEqual(p["valuation_override"] as? Double, 475000)
        f.valuation = "£475,250.50"; p = f.payload(now: now)!; XCTAssertEqual(p["valuation_override"] as? Double, 475250.5)
        let data = try! JSONSerialization.data(withJSONObject: valid().payload(now: now)!); XCTAssertTrue(String(decoding: data, as: UTF8.self).contains(#""valuation_override":null"#), "a real JSON null on the wire")
        let edit = PropertyForm.editing((decodeFixture("property_list_own_valuation") as PropertyList).properties[0])
        XCTAssertEqual(edit.payload(now: now)?["valuation_override"] as? Double, 475000, "an edit that does not touch it re-sends it")
        var cleared = edit; cleared.valuation = ""; XCTAssertTrue(cleared.payload(now: now)?["valuation_override"] is NSNull, "clearing the field clears it on the server")
    }
    func testNoteSelection() {
        let hpi: PropertyCalculation = decodeFixture("property_calculate"), own: PropertyCalculation = decodeFixture("property_calculate_own_valuation")
        let est = "Area estimate (UK House Price Index): £402,535. Enter your own figure to replace it."
        XCTAssertEqual(PropertyValuation.note(typed: "", isEditing: true, summary: hpi.results?.summary), est)
        XCTAssertEqual(PropertyValuation.note(typed: "", isEditing: false, summary: hpi.results?.summary), PropertyValuation.emptyNote, "no estimate for a new home")
        XCTAssertEqual(PropertyValuation.note(typed: "", isEditing: true, summary: own.results?.summary), PropertyValuation.emptyNote, "the summary shows your figure, not the estimate")
        XCTAssertEqual(PropertyValuation.note(typed: "", isEditing: true, summary: nil), PropertyValuation.emptyNote)
        var noValue = hpi.results!.summary; noValue.currentValuation = nil; XCTAssertEqual(PropertyValuation.note(typed: "", isEditing: true, summary: noValue), PropertyValuation.emptyNote)
        XCTAssertEqual(PropertyValuation.note(typed: "1", isEditing: true, summary: hpi.results?.summary), "Your figure. It is also used for this home on your Holdings page.")
        XCTAssertEqual(PropertyValuation.note(typed: "abc", isEditing: false, summary: nil), PropertyValuation.typedNote, "any typed text switches to the 'your figure' note")
        XCTAssertEqual(PropertyValuation.emptyNote, "Leave empty to use the area estimate (UK House Price Index), or enter your own figure.")
    }
    func testLinkedHoldingSymbols() {
        XCTAssertTrue(PropertyValuation.isLinkedHolding(symbol: "PROP_home-1")); XCTAssertFalse(PropertyValuation.isLinkedHolding(symbol: "MSFT")); XCTAssertFalse(PropertyValuation.isLinkedHolding(symbol: nil))
        XCTAssertEqual(PropertyValuation.propertyId(fromHoldingSymbol: "PROP_home-1"), "home-1"); XCTAssertNil(PropertyValuation.propertyId(fromHoldingSymbol: "PROP_")); XCTAssertNil(PropertyValuation.propertyId(fromHoldingSymbol: "AAPL"))
    }
}

@MainActor
final class PropertyValuationViewModelTests: XCTestCase {
    var env: TestEnv!; var stubs: SyncStubs!
    override func setUp() async throws { env = TestEnv(); stubs = SyncStubs() }
    private func text(_ n: String) -> String { String(decoding: fixture(n), as: UTF8.self) }
    private func loaded(list: String = "property_list", calc: String = "property_calculate") async -> PropertyViewModel {
        stubs.ok("GET", "/api/property", text(list)); stubs.ok("POST", "/api/property/calculate", text(calc))
        let vm = PropertyViewModel(repo: env.repo); vm.load()
        await syncWait("property phase") { vm.phase != .loading }
        return vm
    }

    func testSavingAFigureSendsTheNumberThenShowsTheSourceFromTheReload() async {
        let vm = await loaded()
        stubs.ok("POST", "/api/property", text("property_list_own_valuation")); stubs.ok("GET", "/api/property", text("property_list_own_valuation"))
        stubs.ok("POST", "/api/property/calculate", text("property_calculate_own_valuation"))
        var f = PropertyForm.editing(vm.list.properties[0]); f.valuation = "475000"
        let err = await vm.save(f); XCTAssertNil(err)
        XCTAssertEqual(stubs.bodyJSON("POST", "/api/property")?["valuation_override"] as? Double, 475000)
        XCTAssertEqual(vm.calc?.results?.summary.valuationSource, "Your valuation"); XCTAssertEqual(vm.calc?.results?.summary.currentValuation, 475000)
        XCTAssertEqual(vm.list.properties[0].valuationOverride, 475000)
    }
    func testClearingTheFieldSendsAnExplicitNull() async {
        let vm = await loaded(list: "property_list_own_valuation", calc: "property_calculate_own_valuation")
        stubs.ok("POST", "/api/property", text("property_list")); stubs.ok("GET", "/api/property", text("property_list")); stubs.ok("POST", "/api/property/calculate", text("property_calculate"))
        var f = PropertyForm.editing(vm.list.properties[0]); XCTAssertEqual(f.valuation, "475000"); f.valuation = ""
        _ = await vm.save(f)
        let raw = stubs.requests("POST", "/api/property").first.flatMap { syncBodyData($0) }.map { String(decoding: $0, as: UTF8.self) } ?? ""
        XCTAssertTrue(raw.contains(#""valuation_override":null"#), raw)
        XCTAssertEqual(vm.calc?.results?.summary.valuationSource, PropertyValuation.hpiSource)
    }
    func testAnInvalidFigureIsNeverSent() async {
        let vm = await loaded()
        var f = PropertyForm.editing(vm.list.properties[0]); f.valuation = "0"
        let err = await vm.save(f); XCTAssertEqual(err, "Fix the highlighted fields first."); XCTAssertEqual(stubs.count("POST", "/api/property"), 0)
    }
    func testASaveTellsOtherScreensToReloadBecauseTheHoldingsLineChanged() async {
        let vm = await loaded(); stubs.ok("POST", "/api/property", text("property_list"))
        let before = env.repo.events.version
        _ = await vm.save(PropertyForm.editing(vm.list.properties[0]))
        await syncWait("event") { self.env.repo.events.version > before }
    }
    func testAHoldingsEditReloadsThePropertyFiguresOnceAndOnlyWhenIdle() async {
        let vm = await loaded()
        XCTAssertEqual(stubs.count("POST", "/api/property/calculate"), 1)
        stubs.ok("POST", "/api/property/calculate", text("property_calculate_own_valuation"))
        await vm.dataChanged()
        XCTAssertEqual(stubs.count("POST", "/api/property/calculate"), 2); XCTAssertEqual(vm.calc?.results?.summary.valuationSource, "Your valuation")
        XCTAssertEqual(stubs.bodyJSON("POST", "/api/property/calculate")?["property_id"] as? String, "home-1")
        let idle = PropertyViewModel(repo: env.repo); await idle.dataChanged()
        XCTAssertEqual(stubs.count("POST", "/api/property/calculate"), 2, "a screen that never loaded does not fetch on someone else's change")
    }
}
