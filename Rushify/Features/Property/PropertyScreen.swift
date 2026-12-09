import SwiftUI

private extension View {
    func propId(_ id: String) -> some View { accessibilityIdentifier(id) }
}

/// Small green "Beta" marker, used in the More list and on the Property screen's header.
struct BetaBadge: View {
    var body: some View {
        Text("Beta").font(.r(10, .semibold)).foregroundStyle(RColors.gain)
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(RColors.gain.opacity(0.16), in: Capsule())
            .overlay(Capsule().strokeBorder(RColors.gain.opacity(0.3)))
            .accessibilityLabel("Beta")
            .accessibilityIdentifier("property_beta_badge")
    }
}

/// Which sheet is open.
private enum PropertySheet: Identifiable {
    case form(PropertyForm)
    case sales
    var id: String {
        switch self { case .form(let f): return "form-\(f.id ?? "new")"; case .sales: return "sales" }
    }
}

/// UK home equity (Beta): portfolio, per-home figures, charts, LTV milestones, overpayment what-if and the add/edit form.
/// Pushed inside the More NavigationStack, so the tab bar is hidden.
struct PropertyScreen: View {
    let repo: Repository
    @ObservedObject var session: SessionManager
    @StateObject private var vm: PropertyViewModel
    @State private var sheet: PropertySheet?
    @State private var confirmRemove: PropertyItem?

    init(repo: Repository, session: SessionManager) {
        self.repo = repo; self.session = session
        _vm = StateObject(wrappedValue: PropertyViewModel(repo: repo))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                header
                if let n = vm.notice { Banner(text: n, color: RColors.loss).propId("property_notice") }
                content
            }
            .padding(16)
        }
        .refreshable { await vm.refresh() }
        .background(RColors.bg)
        .navigationTitle("Property").navigationBarTitleDisplayMode(.inline)
        .task { vm.load() }
        .sheet(item: $sheet) { s in
            switch s {
            case .form(let f): PropertyFormSheet(vm: vm, initial: f, onClose: { sheet = nil })
            case .sales: PropertySalesSheet(record: vm.calc?.salesRecord, onClose: { sheet = nil })
            }
        }
        .alert(PropertyMessages.removeTitle(confirmRemove?.name ?? ""), isPresented: Binding(get: { confirmRemove != nil }, set: { if !$0 { confirmRemove = nil } }), presenting: confirmRemove) { p in
            Button("Remove", role: .destructive) { confirmRemove = nil; if let id = p.id { Task { _ = await vm.remove(id) } } }.propId("property_confirm_remove")
            Button("Cancel", role: .cancel) { confirmRemove = nil }
        } message: { _ in Text(PropertyMessages.removeMessage) }
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text("UK Property Equity").font(.r(20, .bold)).foregroundStyle(RColors.text).propId("property_title")
                BetaBadge()
            }
            HStack(spacing: 6) {
                Circle().fill(RColors.gain).frame(width: 6, height: 6)
                Text("Live UK HPI").font(.r(11, .semibold)).foregroundStyle(RColors.gain)
            }
            if let c = vm.calc, let p = c.property, vm.phase == .ready {
                Muted(PropertyFmt.headline(p, c.location)).propId("property_headline")
            } else {
                Muted("Track and project your UK real estate equity backed by HM Land Registry & UK HPI")
            }
        }
    }

    // MARK: States

    @ViewBuilder private var content: some View {
        switch vm.phase {
        case .loading:
            VStack(spacing: 10) {
                ProgressView().tint(RColors.accent)
                Muted(PropertyMessages.loading)
            }.frame(maxWidth: .infinity).padding(.vertical, 40).propId("property_loading")
        case .forbidden(let m):
            REmptyState(icon: "lock.fill", title: "Property Beta is off", message: m).propId("property_forbidden")
        case .failed(let m):
            ErrorState(message: m) { Task { await vm.refresh() } }.propId("property_error")
        case .empty:
            PropertyEmptyState { sheet = .form(PropertyForm.blank(count: 0)) }
        case .ready:
            ready
        }
    }

    @ViewBuilder private var ready: some View {
        if let c = vm.calc, let p = c.property, let r = c.results {
            if let e = vm.staleError { Banner(text: "Offline or server error — showing saved data. \(e)").propId("property_stale") }
            AsOfBar(asOf: vm.calcAt, error: nil, hasData: true, loading: vm.refreshing, label: vm.calcAt.map { "Updated \(Fmt.stamp($0))" })
            actions(p)
            switcher(p)
            if vm.portfolioMode { PropertyPortfolioCard(portfolio: c.portfolio) }
            PropertyAddressCard(property: p, location: c.location, hpi: c.hpiMeta)
            if let s = c.salesRecord, s.hasRecord { PropertySalesBanner(record: s) { sheet = .sales } }
            PropertyStatCards(summary: r.summary)
            PropertyChartSection(vm: vm, results: r)
            PropertyMilestonesCard(summary: r.summary, milestones: r.milestones)
            PropertyBreakdownCard(summary: r.summary, breakdown: r.breakdown)
        } else {
            ErrorState(message: "No figures came back for this home.") { Task { await vm.refresh() } }.propId("property_error")
        }
    }

    // MARK: Actions and switcher

    private func actions(_ p: PropertyItem) -> some View {
        let ds = vm.dashboardSync
        return VStack(alignment: .leading, spacing: 8) {
            if let m = ds.message {
                Banner(text: (ds.failed ? "" : "✓ ") + m, color: ds.failed ? RColors.loss : RColors.gain).propId("property_sync_message")
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                Button { Task { await vm.syncToDashboard() } } label: { Text(ds.syncing ? "Syncing…" : "Sync to Dashboard").frame(maxWidth: .infinity) }
                    .buttonStyle(RSecondaryButtonStyle()).disabled(ds.syncing).propId("property_sync_dashboard")
                Button { Task { await vm.refresh() } } label: { Text(vm.refreshing ? "Syncing…" : "Sync Live Data").frame(maxWidth: .infinity) }
                    .buttonStyle(RSecondaryButtonStyle()).disabled(vm.refreshing).propId("property_refresh")
                Button { sheet = .form(PropertyForm.editing(p)) } label: { Text("Settings").frame(maxWidth: .infinity) }
                    .buttonStyle(RSecondaryButtonStyle()).propId("property_settings")
                Button { confirmRemove = p } label: { Text("Remove").frame(maxWidth: .infinity) }
                    .buttonStyle(RSecondaryButtonStyle(destructive: true)).propId("property_remove")
            }
        }
    }

    private func switcher(_ current: PropertyItem) -> some View {
        let homes = vm.list.properties
        return RCard {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(homes.enumerated()), id: \.offset) { i, h in
                        Chip(text: h.name.isEmpty ? "Home \(i + 1)" : h.name, selected: h.id == current.id && !vm.portfolioMode) {
                            if let id = h.id { Task { await vm.switchHome(id) } }
                        }.propId("property_home_\(i)")
                    }
                }
            }
            HStack(spacing: 8) {
                Button { sheet = .form(PropertyForm.blank(count: homes.count)) } label: { Text("+ Add Home (\(homes.count)/\(PropertyLimits.maxProperties))") }
                    .buttonStyle(RSecondaryButtonStyle()).disabled(!vm.canAddHome).propId("property_add")
                Button { vm.portfolioMode.toggle() } label: { Text("Portfolio View") }
                    .buttonStyle(RSecondaryButtonStyle()).propId("property_portfolio_toggle")
                    .accessibilityValue(vm.portfolioMode ? "on" : "off")
            }
            if !vm.canAddHome { Muted(PropertyLimits.capMessage).propId("property_cap_note") }
        }
    }
}

// MARK: Empty state

private struct PropertyEmptyState: View {
    let onAdd: () -> Void
    var body: some View {
        VStack(spacing: 12) {
            RCard {
                Image(systemName: "house.fill").font(.r(28)).foregroundStyle(RColors.gain)
                Text("Track Your Home Equity").font(.r(18, .bold)).foregroundStyle(RColors.text)
                Muted("You don't have any properties linked to your account yet. Add your primary home or buy-to-let property to calculate live equity, mortgage amortisation, and Land Registry sold-price records.")
                Button(action: onAdd) { Text("+ Add Your Home") }.buttonStyle(RPrimaryButtonStyle()).padding(.top, 6).propId("property_add_first")
            }
            tip("Official Land Registry", "Auto-fill previous sales prices and register your property by Ordnance Survey UPRN.")
            tip("UK House Price Index", "Track valuation growth indexed to your local authority and property type.")
            tip("Dashboard Sync", "Seamlessly reflect your property's net equity inside your Net Worth Dashboard.")
        }.propId("property_empty")
    }
    private func tip(_ title: String, _ body: String) -> some View {
        RCard { Text(title).font(.r(13, .semibold)).foregroundStyle(RColors.gain); Muted(body) }
    }
}

// MARK: Portfolio

private struct PropertyPortfolioCard: View {
    let portfolio: PropertyPortfolio
    var body: some View {
        RCard {
            HStack {
                SectionTitle("Full Property Portfolio Overview")
                Spacer()
                Text("LTV \(PropertyFmt.pct(portfolio.portfolioLtv))").font(.r(12, .semibold)).foregroundStyle(RColors.accent)
                    .padding(.horizontal, 8).padding(.vertical, 3).background(RColors.accent.opacity(0.14), in: Capsule())
            }
            Muted("Combined assets across \(portfolio.propertyCount) homes")
            HStack { Stat(label: "Total Valuation", value: PropertyFmt.gbp(portfolio.totalValuation)); Stat(label: "Total Mortgage Debt", value: PropertyFmt.gbp(portfolio.totalMortgage)) }
            HStack { Stat(label: "Total Net Equity", value: PropertyFmt.gbp(portfolio.totalEquity), color: RColors.gain); Stat(label: "Tracked Homes", value: "\(portfolio.propertyCount) / \(portfolio.maxProperties)") }
            ForEach(Array(portfolio.items.enumerated()), id: \.offset) { i, item in
                Divider().overlay(Color.rHairline)
                HStack {
                    VStack(alignment: .leading, spacing: 2) { Text(item.name).font(.r(14, .semibold)).foregroundStyle(RColors.text); Muted(item.postcode ?? "") }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) { Num(PropertyFmt.gbp(item.equity), color: RColors.gain, bold: true); Muted("LTV \(PropertyFmt.pct(item.ltv))") }
                }.accessibilityElement(children: .combine).propId("property_portfolio_item_\(i)")
            }
        }
        .accessibilityElement(children: .contain).propId("property_portfolio")
    }
}

// MARK: Address, sales

private struct PropertyAddressCard: View {
    let property: PropertyItem
    let location: PropertyLocation?
    let hpi: HpiMeta?
    var body: some View {
        RCard {
            Text(property.name).font(.r(16, .bold)).foregroundStyle(RColors.text)
            Text("\(property.addressLine.isEmpty ? (location?.district ?? "") : property.addressLine), \(property.postcode)").font(.r(13)).foregroundStyle(RColors.text)
            if let u = property.uprn, !u.isEmpty { Text("UPRN: \(u)").font(.r(12, .semibold)).foregroundStyle(RColors.accent).propId("property_uprn") }
            else { Muted("UPRN: Not set (open Settings to select)").propId("property_uprn") }
            Muted("Official HPI: \(hpi?.latestMonth ?? "Latest") (\(hpi?.regionName ?? ""))")
            Muted("\(PropertyKind.label(for: property.propertyType)) • \(property.isInterestOnly ? "Interest-only" : "Repayment") • \(PropertyFmt.pct(property.annualInterestRate)) • \(property.mortgageTermYears) yrs")
        }
        .accessibilityElement(children: .contain).propId("property_address")
    }
}

private struct PropertySalesBanner: View {
    let record: SalesRecord
    let onHistory: () -> Void
    var body: some View {
        RCard {
            Text("Official Land Registry Sold Record Found").font(.r(13, .semibold)).foregroundStyle(RColors.accent)
            Text("\(PropertyFmt.gbp(record.lastSoldPrice)) on \(PropertyFmt.date(record.lastSoldDate))").font(.r(15, .bold)).foregroundStyle(RColors.text)
            Muted("\(record.tenure ?? "Freehold") • \(record.propertyType ?? "Residential")")
            if let g = record.capitalGrowthSinceLastSale {
                Text("\(PropertyFmt.signedGbp(g)) (\(PropertyFmt.signedPct(record.capitalGrowthSinceLastSalePct))) capital growth since last sale")
                    .font(.r(12, .semibold)).foregroundStyle(RColors.pnl(g))
            }
            if !record.salesHistory.isEmpty {
                Button(action: onHistory) { Text("View Sales History (\(record.salesHistory.count))") }
                    .buttonStyle(RSecondaryButtonStyle()).padding(.top, 4).propId("property_sales_history")
            }
        }
        .accessibilityElement(children: .contain).propId("property_sales_banner")
    }
}

struct PropertySalesSheet: View {
    let record: SalesRecord?
    let onClose: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Land Registry Price Paid Sales History").font(.r(16, .bold)).foregroundStyle(RColors.text)
                Spacer()
                Button(action: onClose) { Image(systemName: "xmark.circle.fill").font(.r(22)).foregroundStyle(RColors.muted) }
                    .accessibilityLabel("Close").propId("property_sales_close")
            }
            Muted("Official recorded transactions registered with HM Land Registry for this address:")
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array((record?.salesHistory ?? []).enumerated()), id: \.offset) { i, tx in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) { Text(PropertyFmt.date(tx.date)).font(.r(13)).foregroundStyle(RColors.text); Muted("\(tx.tenure) \(tx.propertyType)") }
                            Spacer()
                            Num(PropertyFmt.gbp(tx.price), bold: true)
                        }.padding(.vertical, 10).accessibilityElement(children: .combine).propId("property_sale_\(i)")
                        Divider().overlay(Color.rHairline)
                    }
                }
            }
        }
        .padding(20).background(RColors.bg.ignoresSafeArea()).presentationDetents([.medium, .large])
        .accessibilityElement(children: .contain).propId("property_sales_sheet")
    }
}

// MARK: Stat cards

private struct PropertyStatCards: View {
    let summary: PropertySummary
    var body: some View {
        let s = summary
        VStack(spacing: 10) {
            card("valuation", "Property Valuation", PropertyFmt.gbp(s.currentValuation), RColors.text,
                 "\(PropertyFmt.signedGbp(s.valuationChangeGbp)) (\(PropertyFmt.signedPct(s.valuationChangePct)))",
                 "Purchase: \(PropertyFmt.gbp(s.purchasePrice)) (\(s.purchaseDate ?? ""))")
            card("mortgage", "Mortgage Balance", PropertyFmt.gbp(s.currentMortgageBalance), RColors.text,
                 "\(PropertyFmt.gbp(s.principalPaidOff)) paid down", "Repayment: \(PropertyFmt.gbp(s.totalMonthlyPayment)) / mo")
            card("equity", "Net Home Equity", PropertyFmt.gbp(s.currentEquity), RColors.gain,
                 "\(PropertyFmt.signedGbp(s.netEquityGain)) profit", "Original Cash Deposit: \(PropertyFmt.gbp(s.deposit))")
            card("ltv", "Current LTV Ratio", PropertyFmt.pct(s.currentLtv), RColors.warn,
                 PropertyFmt.ltvTier(s.currentLtv), "At Purchase: \(PropertyFmt.pct(s.initialLtv)) LTV")
        }
    }
    private func card(_ id: String, _ title: String, _ value: String, _ color: Color, _ chip: String, _ foot: String) -> some View {
        RCard {
            HStack(alignment: .top) { Muted(title); Spacer(); Text(chip).font(.r(11, .semibold)).foregroundStyle(RColors.muted).multilineTextAlignment(.trailing) }
            Num(value, color: color, size: 24, bold: true)
            Muted(foot)
        }
        .accessibilityElement(children: .contain).propId("property_card_\(id)")
    }
}

// MARK: Chart section

private struct PropertyChartSection: View {
    @ObservedObject var vm: PropertyViewModel
    let results: PropertyResults
    @State private var selected: Int?
    @State private var overText = ""
    @FocusState private var overFocused: Bool

    private var modeBinding: Binding<Int> {
        Binding(get: { vm.mode.rawValue }, set: { vm.mode = PropertyChartMode(rawValue: $0) ?? .historical; selected = nil })
    }

    var body: some View {
        let sim = vm.sim
        let data = PropertyChartData.make(mode: vm.mode, results: results, sim: sim, overpayment: vm.overpayment)
        let colors: [Color] = vm.mode == .overpayment
            ? [RColors.gain, RColors.gain.opacity(0.6), RColors.accent, Color(hex: 0xA78BFA), RColors.warn]
            : [RColors.gain, RColors.accent, Color(hex: 0xA78BFA)]
        RCard {
            SectionTitle("Home Equity Progression")
            Muted("(\(vm.mode.heading))").propId("property_chart_heading")
            RSegmented(titles: PropertyChartMode.allCases.map(\.title), selection: modeBinding, idPrefix: "property_view")
            if vm.mode == .overpayment, let sim { overpaymentPanel(sim) }
            if data.labels.count > 1 {
                PerformanceLineChart(xLabels: data.labels,
                                     lines: zip(data.series, colors).map { PerformanceChartLine(name: $0.name, color: $1, values: $0.values.map { Optional($0) }, dashed: $0.dashed) },
                                     selected: selected, onSelect: { selected = $0 }, height: 210,
                                     description: "Home equity chart, \(vm.mode.heading)", identifier: "property_chart")
                readout(data, colors: colors)
            } else {
                Muted("Not enough data to draw this chart yet.").propId("property_chart_empty")
            }
            legend(sim)
        }
        .accessibilityElement(children: .contain).propId("property_chart_section")
        .onAppear { overText = String(vm.overpayment) }
        .onChange(of: vm.overpayment) { _, v in if !overFocused && Int(overText) != v { overText = String(v) } }
    }

    @ViewBuilder private func readout(_ data: PropertyChartData, colors: [Color]) -> some View {
        let i = min(max(selected ?? data.labels.count - 1, 0), data.labels.count - 1)
        VStack(alignment: .leading, spacing: 4) {
            Text(data.labels[i]).font(.r(12, .semibold)).foregroundStyle(RColors.text).propId("property_chart_readout_date")
            ForEach(Array(data.series.enumerated()), id: \.offset) { si, s in
                HStack(spacing: 6) {
                    Circle().fill(colors[min(si, colors.count - 1)]).frame(width: 8, height: 8)
                    Muted(s.name)
                    Spacer()
                    Num(PropertyFmt.gbp(Decimal(s.values.indices.contains(i) ? s.values[i] : 0)), size: 12)
                }
            }
        }.accessibilityElement(children: .contain).propId("property_chart_readout")
    }

    private func overpaymentPanel(_ sim: OverpaymentSim) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Overpayment Early Payoff Calculator").font(.r(13, .semibold)).foregroundStyle(RColors.warn)
            Muted("Test how extra monthly repayments accelerate your debt-free date and save interest")
            HStack {
                Text("Monthly Overpayment: £").font(.r(13, .semibold)).foregroundStyle(RColors.text)
                TextField("0", text: $overText).keyboardType(.numberPad).focused($overFocused)
                    .font(.r(16)).foregroundStyle(RColors.text).padding(.horizontal, 10).frame(minHeight: 40, maxHeight: 40)
                    .background(RColors.variant, in: RoundedRectangle(cornerRadius: RRadius.control)).frame(maxWidth: 110)
                    .onChange(of: overText) { _, t in
                        let digits = t.filter(\.isNumber)
                        if digits != t { overText = digits }
                        vm.setOverpayment(Int(digits) ?? 0)
                    }
                    .propId("property_overpay_input")
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(PropertyLimits.overpaymentPresets, id: \.self) { amt in
                        Chip(text: "+£\(amt)", selected: vm.overpayment == amt) { vm.setOverpayment(amt); overText = String(amt); overFocused = false }
                            .propId("property_preset_\(amt)")
                    }
                }
            }
            HStack(alignment: .top) {
                impact("Mortgage-Free Date", PropertyFmt.yearMonth(sim.overpaidPayoffDate), "Standard: \(PropertyFmt.yearMonth(sim.standardPayoffDate))", "free_date", RColors.gain)
                impact("Total Interest Saved", PropertyFmt.gbp(Decimal(sim.interestSaved.rounded())), "Direct cash saved", "interest_saved", RColors.text)
            }
            HStack(alignment: .top) {
                impact("Time Shaved Off Term", sim.timeShaved, "\(sim.monthsSaved) payments avoided", "time_saved", RColors.warn)
                impact("Early Closure Status", sim.status, "Accelerated debt elimination", "status", RColors.accent)
            }
        }
        .padding(12).background(RColors.bg.opacity(0.6), in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .contain).propId("property_overpay_panel")
    }

    private func impact(_ title: String, _ value: String, _ foot: String, _ id: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) { Muted(title); Num(value, color: color, size: 15, bold: true); Muted(foot) }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .accessibilityElement(children: .combine).propId("property_impact_\(id)")
    }

    private func legend(_ sim: OverpaymentSim?) -> some View {
        let s = results.summary
        let over = vm.mode == .overpayment
        return VStack(alignment: .leading, spacing: 4) {
            Divider().overlay(Color.rHairline)
            legendRow(RColors.gain, over ? "Accelerated Equity" : "Net Equity", over ? "Debt-Free: \(PropertyFmt.yearMonth(sim?.overpaidPayoffDate))" : PropertyFmt.gbp(s.currentEquity))
            legendRow(RColors.accent, over ? "Total Interest Saved" : "Property Valuation", over ? "\(PropertyFmt.gbp(Decimal((sim?.interestSaved ?? 0).rounded()))) Saved" : PropertyFmt.gbp(s.currentValuation))
            legendRow(Color(hex: 0xA78BFA), over ? "Time Saved" : "Mortgage Balance", over ? "\(sim?.timeShaved ?? "") earlier" : PropertyFmt.gbp(s.currentMortgageBalance))
        }.propId("property_legend")
    }
    private func legendRow(_ c: Color, _ t: String, _ v: String) -> some View {
        HStack(spacing: 8) { Circle().fill(c).frame(width: 9, height: 9); Text(t).font(.r(13, .semibold)).foregroundStyle(RColors.text); Spacer(); Muted(v) }
    }
}

// MARK: Milestones and breakdown

private struct PropertyMilestonesCard: View {
    let summary: PropertySummary
    let milestones: PropertyMilestones
    var body: some View {
        RCard {
            HStack { SectionTitle("UK Remortgaging LTV Milestones"); Spacer(); Text("Current: \(PropertyFmt.pct(summary.currentLtv))").font(.r(12, .semibold)).foregroundStyle(RColors.warn) }
            Muted("Lower LTV unlocks cheaper interest rate bands with institutional lenders")
            ForEach(Array(milestones.all.enumerated()), id: \.offset) { i, m in
                let ok = PropertyFmt.isAchieved(m, currentLtv: summary.currentLtv)
                HStack {
                    Image(systemName: ok ? "checkmark.circle.fill" : "lock.fill").foregroundStyle(ok ? RColors.gain : RColors.muted)
                    Text(m.name).font(.r(14, ok ? .semibold : .regular)).foregroundStyle(ok ? RColors.text : RColors.muted)
                    Spacer()
                    Text(ok ? "Achieved" : "Locked").font(.r(12, .semibold)).foregroundStyle(ok ? RColors.gain : RColors.muted)
                }
                .accessibilityElement(children: .combine).propId("property_milestone_\(i)")
            }
            Group {
                if let n = milestones.next {
                    Text("You are \(PropertyFmt.pct(summary.currentLtv.map { $0 - n.threshold })) away from unlocking the \(n.name) tier. You need approximately \(PropertyFmt.gbp(n.reductionNeededGbp)) in further debt reduction or property price growth.")
                } else {
                    Text("Outstanding! You qualify for the lowest institutional mortgage rates on the UK market (< 60% LTV).").foregroundStyle(RColors.gain)
                }
            }.font(.r(12)).foregroundStyle(RColors.muted).padding(.top, 4).propId("property_next_milestone")
        }
        .accessibilityElement(children: .contain).propId("property_milestones")
    }
}

private struct PropertyBreakdownCard: View {
    let summary: PropertySummary
    let breakdown: PropertyBreakdown
    var body: some View {
        let f = PropertyBreakdownMath.fractions(breakdown, interest: summary.interestPaidToDate)
        RCard {
            SectionTitle("Equity Attribution Breakdown")
            Muted("Where your home wealth and borrowing costs stand")
            row("1. Market Price Appreciation (Capital Growth)", breakdown.capitalGrowth, f[0], RColors.gain, "growth")
            row("2. Mortgage Capital Paid Off (Debt Reduction)", breakdown.principalReduction, f[1], Color(hex: 0xA78BFA), "principal")
            row("3. Initial Cash Deposit at Purchase", breakdown.initialDeposit, f[2], RColors.accent, "deposit")
            row("4. Mortgage Interest Paid to Date (Financing Cost)", summary.interestPaidToDate, f[3], RColors.warn, "interest")
            Divider().overlay(Color.rHairline)
            HStack { Muted("Mortgage Term Elapsed:"); Spacer(); Text(PropertyFmt.termElapsed(summary)).font(.r(12, .semibold)).foregroundStyle(RColors.text).multilineTextAlignment(.trailing) }
                .propId("property_term_elapsed")
        }
        .accessibilityElement(children: .contain).propId("property_breakdown")
    }
    private func row(_ title: String, _ v: Decimal?, _ frac: Double, _ color: Color, _ id: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top) { Text(title).font(.r(12, .medium)).foregroundStyle(RColors.text); Spacer(minLength: 8); Num(PropertyFmt.gbp(v), color: color, size: 13, bold: true) }
            PulseBar(fraction: frac, color: color, height: 8)
        }.accessibilityElement(children: .combine).propId("property_breakdown_\(id)")
    }
}
