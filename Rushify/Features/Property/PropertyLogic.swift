import Foundation

/// Who sees the Property (Beta) entry. The server answers `property_beta_enabled` on /auth/me (already true for admins).
enum PropertyAccess {
    static func isVisible(betaEnabled: Bool) -> Bool { betaEnabled }
}

enum PropertyLimits {
    static let maxProperties = 3
    static let minPrice: Decimal = 1000
    static let termYears = 1...40
    static let maxRate: Decimal = 25
    static let overpaymentPresets = [50, 100, 200, 500]
    static let defaultOverpayment = 200
    static func canAdd(count: Int) -> Bool { count < maxProperties }
    static let capMessage = "Maximum 3 homes reached. Delete a home to add another."
}

/// The HPI sub-index a home is tracked against (the server stores the raw string).
/// Filters the registered-address list from a postcode lookup so the form can show a short, narrowable list instead
/// of every address. The original index is kept because the UPRN is matched to an address by position.
enum PropertyAddressFilter {
    static let pageSize = 6

    struct Match: Equatable { let index: Int; let text: String }
    struct Result: Equatable {
        var visible: [Match]
        var total: Int
        var hiddenCount: Int { max(0, total - visible.count) }
    }

    /// Case-insensitive; every whitespace-separated token of `query` must appear in the address (any order).
    static func filter(_ addresses: [String], query: String, limit: Int = pageSize) -> Result {
        let tokens = query.lowercased().split(whereSeparator: { $0.isWhitespace || $0 == "," }).map(String.init)
        let all = addresses.enumerated().compactMap { i, a -> Match? in
            let hay = a.lowercased()
            return tokens.allSatisfy { hay.contains($0) } ? Match(index: i, text: a) : nil
        }
        return Result(visible: Array(all.prefix(max(0, limit))), total: all.count)
    }
}

enum PropertyKind: String, CaseIterable, Identifiable {
    case detached, semiDetached = "semi-detached", terraced, flat, all
    var id: String { rawValue }
    var label: String {
        switch self {
        case .detached: return "Detached House"
        case .semiDetached: return "Semi-Detached House"
        case .terraced: return "Terraced House"
        case .flat: return "Flat / Apartment"
        case .all: return "Overall Regional Index"
        }
    }
    static func label(for raw: String) -> String { PropertyKind(rawValue: raw)?.label ?? raw.capitalized }

    /// Land Registry type text (e.g. "terraced", "flat-maisonette") to a tracked kind, like the web's auto-fill.
    static func from(landRegistry raw: String?) -> PropertyKind? {
        guard let t = raw?.lowercased(), !t.isEmpty else { return nil }
        if t == "detached" { return .detached }
        if t.contains("semi") { return .semiDetached }
        if t.contains("terrace") { return .terraced }
        if t.contains("flat") || t.contains("maisonette") { return .flat }
        return nil
    }
}

enum PostcodeRules {
    private static let shape = try! NSRegularExpression(pattern: "^(?:[A-Z]{1,2}[0-9][A-Z0-9]?[0-9][A-Z]{2}|GIR0AA)$")
    /// Upper case, no spaces.
    static func compact(_ s: String) -> String { s.filter { !$0.isWhitespace }.uppercased() }
    /// Same shape check as the server (outward + inward code, whitespace-insensitive).
    static func isValid(_ s: String) -> Bool {
        let c = compact(s)
        return shape.firstMatch(in: c, range: NSRange(c.startIndex..., in: c)) != nil
    }
    /// "ox116gs" -> "OX11 6GS".
    static func formatted(_ s: String) -> String {
        let c = compact(s)
        return c.count > 4 ? String(c.dropLast(3)) + " " + String(c.suffix(3)) : c
    }
}

/// The user's own valuation of a home (shared with the linked Holdings line) versus the HM Land Registry UK HPI estimate.
enum PropertyValuation {
    static let userSource = "Your valuation"                    // `results.summary.valuation_source` when the user's figure is used
    static let hpiSource = "HM Land Registry UK HPI"
    static let maxValue: Decimal = 1_000_000_000                // server: gt 0, le 1,000,000,000
    static let invalid = "Current valuation must be a positive amount, or leave it empty to use the area estimate."
    static let tooLarge = "Current valuation cannot be more than £1,000,000,000."
    static let typedNote = "Your figure. It is also used for this home on your Holdings page."
    static let emptyNote = "Leave empty to use the area estimate (UK House Price Index), or enter your own figure."
    static let linkedHoldingNote = "Linked to your Property page: editing this updates the home there too"
    static let holdingPrefix = "PROP_"

    static func isUserSource(_ source: String?) -> Bool { source == userSource }
    static func isLinkedHolding(symbol: String?) -> Bool { symbol?.hasPrefix(holdingPrefix) == true }
    /// "PROP_home-1" -> "home-1".
    static func propertyId(fromHoldingSymbol symbol: String?) -> String? {
        guard let s = symbol, isLinkedHolding(symbol: s), s.count > holdingPrefix.count else { return nil }
        return String(s.dropFirst(holdingPrefix.count))
    }

    /// The text under the "Current valuation (£)" field.
    /// - typed figure: it is the user's own;  - empty, editing a home whose current figure is the HPI estimate: show that estimate;  - otherwise the generic hint.
    static func note(typed: String, isEditing: Bool, summary: PropertySummary?) -> String {
        if !typed.isEmpty { return typedNote }
        if isEditing, let s = summary, s.valuationSource == hpiSource, let v = s.currentValuation {
            return "Area estimate (UK House Price Index): \(PropertyFmt.gbp(v)). Enter your own figure to replace it."
        }
        return emptyNote
    }
}

enum PropertyField: String, CaseIterable { case name, postcode, price, date, deposit, rate, term, overpayment, valuation }

/// The add/edit form as typed (all strings). `validate` mirrors the server's limits so mistakes are caught before sending.
struct PropertyForm: Equatable {
    var id: String?
    var name = ""
    var postcode = ""
    var addressLine = ""
    var uprn = ""
    var kind: PropertyKind = .semiDetached
    var price = ""
    var date = ""
    var deposit = ""
    var rate = ""
    var term = ""
    var overpayment = ""
    var interestOnly = false
    var valuation = ""                 // "" = no figure of my own (the area estimate is used)
    var chimnieKey: String?            // kept as stored: the server clears it when it is not sent

    /// Defaults for a new home, same as the web.
    static func blank(count: Int) -> PropertyForm {
        PropertyForm(name: "Home \(count + 1)", price: "300000", date: "2022-01", deposit: "60000", rate: "4.5", term: "25", overpayment: "0")
    }

    static func editing(_ p: PropertyItem) -> PropertyForm {
        PropertyForm(id: p.id, name: p.name, postcode: p.postcode, addressLine: p.addressLine, uprn: p.uprn ?? "",
                     kind: PropertyKind(rawValue: p.propertyType) ?? .semiDetached,
                     price: PropertyNumbers.plain(p.purchasePrice), date: p.purchaseDate, deposit: PropertyNumbers.plain(p.deposit),
                     rate: PropertyNumbers.plain(p.annualInterestRate), term: String(p.mortgageTermYears),
                     overpayment: PropertyNumbers.plain(p.monthlyOverpayment), interestOnly: p.isInterestOnly,
                     valuation: p.valuationOverride.flatMap { $0 > 0 ? PropertyNumbers.plain($0) : nil } ?? "", chimnieKey: p.chimnieApiKey)
    }

    var isNew: Bool { id == nil }

    static let dateError = "Use YYYY-MM, for example 2022-01."

    func validate(now: Date = Date(), calendar: Calendar = Calendar(identifier: .gregorian)) -> [PropertyField: String] {
        var e: [PropertyField: String] = [:]
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if n.isEmpty { e[.name] = "Give the home a name." } else if n.count > 60 { e[.name] = "Keep the name under 60 characters." }
        if postcode.trimmingCharacters(in: .whitespaces).isEmpty { e[.postcode] = "Enter the UK postcode." }
        else if !PostcodeRules.isValid(postcode) { e[.postcode] = "That is not a valid UK postcode." }

        let p = PropertyNumbers.parse(price)
        if p == nil { e[.price] = "Enter the purchase price." }
        else if p! < PropertyLimits.minPrice { e[.price] = "Purchase price must be at least £1,000." }

        if let msg = Self.dateProblem(date, now: now, calendar: calendar) { e[.date] = msg }

        if let d = PropertyNumbers.parse(deposit) {
            if d < 0 { e[.deposit] = "Deposit cannot be negative." }
            else if let p, d > p { e[.deposit] = "Deposit cannot be more than the purchase price." }
        } else { e[.deposit] = "Enter the cash deposit (0 if none)." }

        if let r = PropertyNumbers.parse(rate) {
            if r < 0 || r > PropertyLimits.maxRate { e[.rate] = "Interest rate must be between 0% and 25%." }
        } else { e[.rate] = "Enter the interest rate." }

        if let t = Int(term.trimmingCharacters(in: .whitespaces)) {
            if !PropertyLimits.termYears.contains(t) { e[.term] = "Mortgage term must be 1 to 40 years." }
        } else { e[.term] = "Enter the mortgage term in whole years." }

        let o = overpayment.trimmingCharacters(in: .whitespaces)
        if !o.isEmpty {
            if let v = PropertyNumbers.parse(o) { if v < 0 { e[.overpayment] = "Overpayment cannot be negative." } }
            else { e[.overpayment] = "Enter a number, or leave it empty." }
        }
        if let problem = Self.valuationProblem(valuation) { e[.valuation] = problem }
        return e
    }

    /// nil when empty (no figure of my own) or a positive amount up to the server's limit; never a silent 0.
    static func valuationProblem(_ s: String) -> String? {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return nil }
        guard let v = PropertyNumbers.parse(t), v > 0 else { return PropertyValuation.invalid }
        return v > PropertyValuation.maxValue ? PropertyValuation.tooLarge : nil
    }

    /// The figure to send: a number, or nil when the field is empty (which the body turns into an explicit JSON null).
    var valuationNumber: Decimal? { PropertyNumbers.parse(valuation) }

    /// nil when valid, else a problem text. `YYYY-MM`, month 1-12, year 1900 up to the current month.
    static func dateProblem(_ s: String, now: Date, calendar: Calendar) -> String? {
        let t = s.trimmingCharacters(in: .whitespaces)
        let parts = t.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 2, parts[0].count == 4, parts[1].count == 2, let y = Int(parts[0]), let m = Int(parts[1]), (1...12).contains(m), y >= 1900 else { return dateError }
        let c = calendar.dateComponents([.year, .month], from: now)
        if let cy = c.year, let cm = c.month, y * 12 + m > cy * 12 + cm { return "Purchase date cannot be in the future." }
        return nil
    }

    /// JSON body for POST /property, or nil while invalid. `id` null creates, an id updates.
    func payload(now: Date = Date()) -> [String: Any]? {
        guard validate(now: now).isEmpty, let price = PropertyNumbers.parse(price), let dep = PropertyNumbers.parse(deposit),
              let rate = PropertyNumbers.parse(rate), let term = Int(term.trimmingCharacters(in: .whitespaces)) else { return nil }
        let over = PropertyNumbers.parse(overpayment) ?? 0
        let uprnText = uprn.trimmingCharacters(in: .whitespaces)
        var body: [String: Any] = [
            "id": id.map { $0 as Any } ?? NSNull(),
            "name": name.trimmingCharacters(in: .whitespacesAndNewlines),
            "postcode": PostcodeRules.formatted(postcode),
            "address_line": addressLine.trimmingCharacters(in: .whitespacesAndNewlines),
            "uprn": uprnText.isEmpty ? NSNull() : uprnText,
            "property_type": kind.rawValue,
            "purchase_price": PropertyNumbers.double(price),
            "purchase_date": date.trimmingCharacters(in: .whitespaces),
            "deposit": PropertyNumbers.double(dep),
            "mortgage_term_years": term,
            "annual_interest_rate": PropertyNumbers.double(rate),
            "monthly_overpayment": PropertyNumbers.double(over),
            "is_interest_only": interestOnly,
            // Always sent: a number sets my own figure, null clears it (back to the estimate). Leaving the key out would mean "unchanged" on the server.
            "valuation_override": valuationNumber.map { PropertyNumbers.double($0) as Any } ?? NSNull(),
        ]
        if let k = chimnieKey, !k.isEmpty { body["chimnie_api_key"] = k }
        return body
    }

    /// Fills price, deposit (20%), date and type from a Land Registry sale, like the web's "Auto-Fill Purchase Details".
    mutating func autoFill(from d: PropertyLookupDetail) {
        if let price = d.lastSoldPrice, price > 0 {
            self.price = PropertyNumbers.plain(price)
            self.deposit = PropertyNumbers.plain((price * Decimal(20) / Decimal(100)).rounded(0))
        }
        if let date = d.lastSoldDate, date.count >= 7 { self.date = String(date.prefix(7)) }
        if let k = PropertyKind.from(landRegistry: d.propertyType) { kind = k }
    }
}

extension Decimal {
    func rounded(_ scale: Int) -> Decimal {
        var v = self, r = Decimal()
        NSDecimalRound(&r, &v, scale, .plain)
        return r
    }
}

enum PropertyNumbers {
    /// "£1,250.50" -> 1250.50. nil when empty or not a number.
    static func parse(_ s: String) -> Decimal? {
        let t = s.replacingOccurrences(of: "£", with: "").replacingOccurrences(of: ",", with: "").trimmingCharacters(in: .whitespaces)
        // Decimal(string:) stops at the first bad character ("4.5abc" -> 4.5), so check the whole text first.
        guard !t.isEmpty, t.range(of: #"^-?(\d+\.?\d*|\.\d+)$"#, options: .regularExpression) != nil else { return nil }
        return Decimal(string: t, locale: Locale(identifier: "en_US_POSIX"))
    }
    static func double(_ d: Decimal) -> Double { NSDecimalNumber(decimal: d).doubleValue }       // request body only
    /// Editable text: no grouping, no trailing zeros.
    static func plain(_ d: Decimal) -> String { NSDecimalNumber(decimal: d).stringValue }
}

enum PropertyFmt {
    /// Whole pounds like the web ("£350,000"); negatives as "-£1,200". nil shows the web's "£0".
    static func gbp(_ v: Decimal?) -> String { Fmt.money(v ?? 0, "GBP", scale: 0) }
    static func signedGbp(_ v: Decimal?) -> String { let d = v ?? 0; return (d >= 0 ? "+" : "") + gbp(d) }
    /// One decimal ("55.5%"). nil shows "0.0%".
    static func pct(_ v: Decimal?) -> String { Fmt.percent(v ?? 0, scale: 1) }
    static func signedPct(_ v: Decimal?) -> String { let d = v ?? 0; return (d >= 0 ? "+" : "") + pct(d) }
    /// "2026-09" -> "Sep 2026"; "N/A" and empty stay "N/A".
    static func yearMonth(_ s: String?) -> String {
        guard let s, s != "N/A" else { return "N/A" }
        let p = s.split(separator: "-")
        guard p.count >= 2, let y = Int(p[0]), let m = Int(p[1]), (1...12).contains(m) else { return s }
        return "\(months[m - 1]) \(y)"
    }
    /// "2021-12-15" -> "15 Dec 2021"; empty shows the web's placeholder.
    static func date(_ s: String?) -> String {
        guard let s, !s.isEmpty else { return "--/--/----" }
        let p = s.prefix(10).split(separator: "-")
        guard p.count == 3, let y = Int(p[0]), let m = Int(p[1]), let d = Int(p[2]), (1...12).contains(m) else { return s }
        return "\(d) \(months[m - 1]) \(y)"
    }
    private static let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    static func ltvTier(_ ltv: Decimal?) -> String {
        let v = ltv ?? 0
        return v <= 60 ? "Prime Tier (< 60%)" : (v <= 75 ? "Competitive Tier (60-75%)" : "Standard Tier")
    }
    static func termElapsed(_ s: PropertySummary) -> String {
        let yrs = Fmt.number(Decimal(s.monthsElapsed) / 12, scale: 1)
        return "\(s.monthsElapsed) mos (\(yrs) yrs) • \(s.monthsRemaining) mos left"
    }
    static func isAchieved(_ m: LtvMilestone, currentLtv: Decimal?) -> Bool { (currentLtv ?? 0) <= m.threshold }

    /// Property line under the title: "My Home: 10 Downing Street, SW1A 2AA • London".
    static func headline(_ p: PropertyItem, _ l: PropertyLocation?) -> String {
        let place = p.addressLine.isEmpty ? (l?.district ?? "") : p.addressLine
        return "\(p.name): \(place), \(p.postcode) • \(l?.region ?? "")"
    }
}

/// Widths of the four equity attribution bars (0...1 of the width), same as the web.
enum PropertyBreakdownMath {
    static func fractions(_ b: PropertyBreakdown, interest: Decimal?) -> [Double] {
        func d(_ v: Decimal?) -> Double { NSDecimalNumber(decimal: v ?? 0).doubleValue }          // bar geometry only
        let parts = [d(b.capitalGrowth), d(b.principalReduction), d(b.initialDeposit), d(interest)]
        let total = parts.reduce(0, +)
        let t = total == 0 ? 1 : total
        return parts.map { min(1, max(0, $0 / t)) }
    }
}

enum PropertyChartMode: Int, CaseIterable { case historical, projection, overpayment
    var title: String { ["Historical", "Forecast", "Overpayment"][rawValue] }
    var heading: String {
        switch self {
        case .historical: return "Month by month actuals"
        case .projection: return "5-Year Future Projection at +3% p.a."
        case .overpayment: return "Overpayment Early Payoff vs Standard Schedule"
        }
    }
}

/// The overpayment what-if, run on the phone (same maths as the web): grows the value 3% a year and compares the standard
/// schedule with one that adds `monthlyOverpayment`. Floating point is fine here: it is an estimate drawn on a chart.
struct OverpaymentSim: Equatable {
    var standardMonths = 0, overpaidMonths = 0
    var standardPayoffDate = "N/A", overpaidPayoffDate = "N/A"
    var monthsSaved = 0
    var interestSaved: Double = 0
    var timeline: [Step] = []
    struct Step: Equatable { var date: String; var valuation: Double; var standardBalance: Double; var overpaidBalance: Double; var standardEquity: Double; var overpaidEquity: Double }

    var yearsSaved: Int { monthsSaved / 12 }
    var remainingMonthsSaved: Int { monthsSaved % 12 }
    var timeShaved: String { "\(yearsSaved) yrs \(remainingMonthsSaved) mos" }
    var status: String { monthsSaved > 0 ? "Debt-Free \(String(format: "%.1f", Double(monthsSaved) / 12)) Yrs Earlier" : "Standard Schedule" }

    static func run(_ calc: PropertyCalculation, overpayment: Double) -> OverpaymentSim? {
        guard let res = calc.results, let prop = calc.property else { return nil }
        let s = res.summary
        func d(_ v: Decimal?) -> Double { NSDecimalNumber(decimal: v ?? 0).doubleValue }
        let rate = d(prop.annualInterestRate) > 0 ? d(prop.annualInterestRate) : 4.5
        let base = d(s.monthlyPayment) > 0 ? d(s.monthlyPayment) : 1000
        return run(balance: d(s.currentMortgageBalance), valuation: d(s.currentValuation), annualRate: rate, basePayment: base,
                   interestOnly: prop.isInterestOnly, lastDate: res.timeSeries.last?.date ?? "2024-01", overpayment: max(0, overpayment))
    }

    static func run(balance: Double, valuation: Double, annualRate: Double, basePayment: Double, interestOnly: Bool, lastDate: String, overpayment: Double) -> OverpaymentSim {
        let monthlyRate = annualRate / 100 / 12
        let monthlyGrowth = pow(1.03, 1.0 / 12) - 1
        let parts = lastDate.split(separator: "-")
        var y = Int(parts.first ?? "2024") ?? 2024, m = parts.count > 1 ? (Int(parts[1]) ?? 1) : 1
        let maxMonths = 480
        var std = balance, over = balance, val = valuation
        var stdInterest = 0.0, overInterest = 0.0
        var stdMonth: Int?, overMonth: Int?
        var stdDate = "N/A", overDate = "N/A"
        var timeline: [Step] = []
        for step in 1...maxMonths {
            m += 1; if m > 12 { m = 1; y += 1 }
            let date = String(format: "%04d-%02d", y, m)
            val *= 1 + monthlyGrowth
            if std > 0 {
                let i = std * monthlyRate
                if !interestOnly {
                    let prin = min(std, max(0, basePayment - i))
                    if prin > 0 { std = max(0, std - prin); stdInterest += i } else { std = 0 }
                } else { stdInterest += i }
                if std <= 0 && stdMonth == nil { stdMonth = step; stdDate = date }
            }
            if over > 0 {
                let i = over * monthlyRate
                if !interestOnly {
                    let prin = min(over, max(0, basePayment + overpayment - i))
                    if prin > 0 { over = max(0, over - prin); overInterest += i } else { over = 0 }
                } else {
                    overInterest += i
                    if overpayment > 0 { over = max(0, over - overpayment) }
                }
                if over <= 0 && overMonth == nil { overMonth = step; overDate = date }
            }
            timeline.append(Step(date: date, valuation: val.rounded(), standardBalance: std.rounded(), overpaidBalance: over.rounded(),
                                 standardEquity: max(0, val - std).rounded(), overpaidEquity: max(0, val - over).rounded()))
            if std <= 0 && over <= 0 { break }
        }
        let sm = stdMonth ?? maxMonths, om = overMonth ?? maxMonths
        let cutoff = min(timeline.count, (sm == 0 ? 300 : sm) + 6)
        let sliced = Array(timeline.prefix(cutoff))
        let stride = sliced.count > 120 ? 3 : (sliced.count > 60 ? 2 : 1)
        let sampled = sliced.enumerated().filter { $0.offset % stride == 0 }.map { $0.element }
        return OverpaymentSim(standardMonths: sm, overpaidMonths: om, standardPayoffDate: stdDate, overpaidPayoffDate: overDate,
                              monthsSaved: max(0, sm - om), interestSaved: max(0, stdInterest - overInterest), timeline: sampled)
    }
}

/// What a chart shows: labels along the bottom and named lines (values may be missing).
struct PropertySeries: Equatable {
    var name: String
    var values: [Double]
    var dashed = false
}
struct PropertyChartData: Equatable {
    var labels: [String]
    var series: [PropertySeries]

    static func make(mode: PropertyChartMode, results: PropertyResults, sim: OverpaymentSim?, overpayment: Int) -> PropertyChartData {
        func d(_ v: Decimal) -> Double { NSDecimalNumber(decimal: v).doubleValue }
        switch mode {
        case .historical, .projection:
            let pts = mode == .historical ? results.timeSeries : results.projections
            let dash = mode == .projection
            return PropertyChartData(labels: pts.map { PropertyFmt.yearMonth($0.date) }, series: [
                PropertySeries(name: "Net Home Equity", values: pts.map { d($0.equity) }),
                PropertySeries(name: "Property Valuation", values: pts.map { d($0.valuation) }, dashed: dash),
                PropertySeries(name: "Mortgage Balance", values: pts.map { d($0.mortgageBalance) }, dashed: dash),
            ])
        case .overpayment:
            let t = sim?.timeline ?? []
            return PropertyChartData(labels: t.map { PropertyFmt.yearMonth($0.date) }, series: [
                PropertySeries(name: "Accelerated Equity (+£\(overpayment)/mo)", values: t.map(\.overpaidEquity)),
                PropertySeries(name: "Standard Equity", values: t.map(\.standardEquity), dashed: true),
                PropertySeries(name: "Valuation (+3% p.a.)", values: t.map(\.valuation), dashed: true),
                PropertySeries(name: "Standard Mortgage", values: t.map(\.standardBalance), dashed: true),
                PropertySeries(name: "Overpaid Mortgage", values: t.map(\.overpaidBalance)),
            ])
        }
    }
}

/// Texts for failures and notices, so every state reads the same.
enum PropertyMessages {
    static let notEnabled = "Property Beta is not enabled for your account."
    static let loading = "Loading official Land Registry equity data…"
    static let tooManyLookups = "Too many lookups. Please slow down."
    static func removeTitle(_ name: String) -> String { "Remove \"\(name.isEmpty ? "this property" : name)\"?" }
    static let removeMessage = "It will no longer appear on your property page. A copy synced to your dashboard is removed too."

    enum Kind: Equatable { case forbidden, rateLimited, other }
    static func kind(_ error: Error) -> Kind {
        switch error as? ApiError {
        case .locked?: return .forbidden
        case .rateLimited?: return .rateLimited
        default: return .other
        }
    }
    static func text(_ error: Error) -> String {
        switch error as? ApiError {
        case .locked(let m)?: return m.isEmpty ? notEnabled : m
        case .rateLimited(let m, _)?: return m
        case let e?: return e.message
        case nil: return error.localizedDescription
        }
    }
    static func lookupResultText(_ l: PropertyLookup) -> String {
        if !l.success { return l.error ?? "Lookup failed." }
        if l.addresses.isEmpty && l.uprns.isEmpty { return "No addresses found for \(l.postcode). You can still type the address." }
        if l.addresses.isEmpty { return "No registered addresses found, but \(Fmt.plural(l.uprns.count, "UPRN")) matched this postcode." }
        return "\(Fmt.plural(l.addresses.count, "address", "addresses")) found."
    }
}
