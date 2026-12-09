import Foundation

/// One tracked home (GET /property, POST /property). `id` is the server's external id (a string), nil only for a new one being created.
struct PropertyItem: Equatable {
    var id: String?
    var name = ""
    var postcode = ""
    var addressLine = ""
    var uprn: String?
    var propertyType = "semi-detached"
    var purchasePrice: Decimal = 0
    var purchaseDate = ""            // "YYYY-MM"
    var deposit: Decimal = 0
    var mortgageTermYears = 25
    var annualInterestRate: Decimal = 0
    var monthlyOverpayment: Decimal = 0
    var isInterestOnly = false
    var chimnieApiKey: String?
    /// The user's own current valuation (nil = the UK HPI estimate is used) and when it was set (ISO text).
    var valuationOverride: Decimal?
    var valuationOverrideAt: String?
    /// Every key the server sends for a home that this model reads (a contract test fails when the server adds one that is missing here).
    static let modelledKeys: Set<String> = ["id", "name", "postcode", "address_line", "uprn", "property_type", "purchase_price", "purchase_date", "deposit",
        "mortgage_term_years", "annual_interest_rate", "monthly_overpayment", "is_interest_only", "chimnie_api_key", "valuation_override", "valuation_override_at"]
}
extension PropertyItem: Decodable {
    init(from decoder: Decoder) throws {
        let f = try Fields(decoder)
        id = f.str("id"); name = f.str("name") ?? ""; postcode = f.str("postcode") ?? ""; addressLine = f.str("address_line") ?? ""
        uprn = f.str("uprn"); propertyType = f.str("property_type") ?? "semi-detached"
        purchasePrice = f.dec("purchase_price") ?? 0; purchaseDate = f.str("purchase_date") ?? ""; deposit = f.dec("deposit") ?? 0
        mortgageTermYears = f.int("mortgage_term_years") ?? 25; annualInterestRate = f.dec("annual_interest_rate") ?? 0
        monthlyOverpayment = f.dec("monthly_overpayment") ?? 0; isInterestOnly = f.bool("is_interest_only") ?? false
        chimnieApiKey = f.str("chimnie_api_key")
        valuationOverride = f.dec("valuation_override"); valuationOverrideAt = f.str("valuation_override_at")
    }
}

/// GET /property and the answer of POST /property and DELETE /property/{id}.
struct PropertyList: Equatable {
    var activePropertyId: String?
    var properties: [PropertyItem] = []
}
extension PropertyList: Decodable {
    init(from decoder: Decoder) throws {
        let f = try Fields(decoder)
        activePropertyId = f.str("active_property_id"); properties = f.list("properties")
    }
}

struct PropertySummary: Equatable {
    var purchasePrice: Decimal?; var purchaseDate: String?; var deposit: Decimal?; var initialLoan: Decimal?
    var currentValuation: Decimal?; var valuationSource: String?; var valuationChangeGbp: Decimal?; var valuationChangePct: Decimal?
    var currentMortgageBalance: Decimal?; var principalPaidOff: Decimal?; var interestPaidToDate: Decimal?
    var currentEquity: Decimal?; var netEquityGain: Decimal?; var currentLtv: Decimal?; var initialLtv: Decimal?
    var monthlyPayment: Decimal?; var monthlyOverpayment: Decimal?; var totalMonthlyPayment: Decimal?
    var monthsElapsed = 0; var monthsRemaining = 0
}
extension PropertySummary: Decodable {
    init(from decoder: Decoder) throws {
        let f = try Fields(decoder)
        purchasePrice = f.dec("purchase_price"); purchaseDate = f.str("purchase_date"); deposit = f.dec("deposit"); initialLoan = f.dec("initial_loan")
        currentValuation = f.dec("current_valuation"); valuationSource = f.str("valuation_source")
        valuationChangeGbp = f.dec("valuation_change_gbp"); valuationChangePct = f.dec("valuation_change_pct")
        currentMortgageBalance = f.dec("current_mortgage_balance"); principalPaidOff = f.dec("principal_paid_off"); interestPaidToDate = f.dec("interest_paid_to_date")
        currentEquity = f.dec("current_equity"); netEquityGain = f.dec("net_equity_gain"); currentLtv = f.dec("current_ltv"); initialLtv = f.dec("initial_ltv")
        monthlyPayment = f.dec("monthly_payment"); monthlyOverpayment = f.dec("monthly_overpayment"); totalMonthlyPayment = f.dec("total_monthly_payment")
        monthsElapsed = f.int("months_elapsed") ?? 0; monthsRemaining = f.int("months_remaining") ?? 0
    }
}

struct PropertyBreakdown: Equatable {
    var capitalGrowth: Decimal?; var principalReduction: Decimal?; var initialDeposit: Decimal?; var interestPaid: Decimal?
}
extension PropertyBreakdown: Decodable {
    init(from decoder: Decoder) throws {
        let f = try Fields(decoder)
        capitalGrowth = f.dec("capital_growth"); principalReduction = f.dec("principal_reduction"); initialDeposit = f.dec("initial_deposit"); interestPaid = f.dec("interest_paid")
    }
}

struct LtvMilestone: Equatable { var threshold: Decimal = 0; var name = ""; var achieved = false }
extension LtvMilestone: Decodable {
    init(from decoder: Decoder) throws {
        let f = try Fields(decoder)
        threshold = f.dec("threshold") ?? 0; name = f.str("name") ?? ""; achieved = f.bool("achieved") ?? false
    }
}
struct NextMilestone: Equatable { var name = ""; var threshold: Decimal = 0; var reductionNeededGbp: Decimal = 0 }
extension NextMilestone: Decodable {
    init(from decoder: Decoder) throws {
        let f = try Fields(decoder)
        name = f.str("name") ?? ""; threshold = f.dec("threshold") ?? 0; reductionNeededGbp = f.dec("reduction_needed_gbp") ?? 0
    }
}
struct PropertyMilestones: Equatable { var all: [LtvMilestone] = []; var next: NextMilestone? }
extension PropertyMilestones: Decodable {
    init(from decoder: Decoder) throws {
        let f = try Fields(decoder)
        all = f.list("all"); next = f.obj("next")
    }
}

/// One month of the history or the 5-year projection.
struct PropertyPoint: Equatable { var date = ""; var valuation: Decimal = 0; var mortgageBalance: Decimal = 0; var equity: Decimal = 0; var ltv: Decimal = 0 }
extension PropertyPoint: Decodable {
    init(from decoder: Decoder) throws {
        let f = try Fields(decoder)
        date = f.str("date") ?? ""; valuation = f.dec("valuation") ?? 0; mortgageBalance = f.dec("mortgage_balance") ?? 0
        equity = f.dec("equity") ?? 0; ltv = f.dec("ltv") ?? 0
    }
}

struct PropertyResults: Equatable {
    var summary = PropertySummary()
    var breakdown = PropertyBreakdown()
    var milestones = PropertyMilestones()
    var timeSeries: [PropertyPoint] = []
    var projections: [PropertyPoint] = []
}
extension PropertyResults: Decodable {
    init(from decoder: Decoder) throws {
        let f = try Fields(decoder)
        summary = f.obj("summary") ?? PropertySummary(); breakdown = f.obj("breakdown") ?? PropertyBreakdown()
        milestones = f.obj("milestones") ?? PropertyMilestones(); timeSeries = f.list("time_series"); projections = f.list("projections")
    }
}

struct PropertyLocation: Equatable { var district: String?; var region: String?; var gssCode: String?; var postcode: String? }
extension PropertyLocation: Decodable {
    init(from decoder: Decoder) throws {
        let f = try Fields(decoder)
        district = f.str("district"); region = f.str("region"); gssCode = f.str("gss_code"); postcode = f.str("postcode")
    }
}
struct HpiMeta: Equatable { var regionName: String?; var latestMonth: String?; var latestHpi: Decimal?; var earliestMonth: String? }
extension HpiMeta: Decodable {
    init(from decoder: Decoder) throws {
        let f = try Fields(decoder)
        regionName = f.str("region_name"); latestMonth = f.str("latest_month"); latestHpi = f.dec("latest_hpi"); earliestMonth = f.str("earliest_month")
    }
}

/// One Land Registry Price Paid transaction.
struct PropertySale: Equatable { var price: Decimal = 0; var date = ""; var propertyType = ""; var tenure = ""; var newBuild = false }
extension PropertySale: Decodable {
    init(from decoder: Decoder) throws {
        let f = try Fields(decoder)
        price = f.dec("price") ?? 0; date = f.str("date") ?? ""; propertyType = f.str("property_type") ?? ""; tenure = f.str("tenure") ?? ""
        newBuild = f.bool("new_build") ?? false
    }
}
struct SalesRecord: Equatable {
    var hasRecord = false
    var matchedAddress: String?
    var lastSoldPrice: Decimal?; var lastSoldDate: String?; var propertyType: String?; var tenure: String?
    var salesHistory: [PropertySale] = []
    var capitalGrowthSinceLastSale: Decimal?; var capitalGrowthSinceLastSalePct: Decimal?
}
extension SalesRecord: Decodable {
    init(from decoder: Decoder) throws {
        let f = try Fields(decoder)
        hasRecord = f.bool("has_record") ?? false; matchedAddress = f.str("matched_address")
        lastSoldPrice = f.dec("last_sold_price"); lastSoldDate = f.str("last_sold_date"); propertyType = f.str("property_type"); tenure = f.str("tenure")
        salesHistory = f.list("sales_history")
        capitalGrowthSinceLastSale = f.dec("capital_growth_since_last_sale"); capitalGrowthSinceLastSalePct = f.dec("capital_growth_since_last_sale_pct")
    }
}

struct PortfolioItem: Equatable { var id: String?; var name = ""; var postcode: String?; var valuation: Decimal?; var mortgage: Decimal?; var equity: Decimal?; var ltv: Decimal? }
extension PortfolioItem: Decodable {
    init(from decoder: Decoder) throws {
        let f = try Fields(decoder)
        id = f.str("id"); name = f.str("name") ?? ""; postcode = f.str("postcode")
        valuation = f.dec("valuation"); mortgage = f.dec("mortgage"); equity = f.dec("equity"); ltv = f.dec("ltv")
    }
}
struct PropertyPortfolio: Equatable {
    var propertyCount = 0; var maxProperties = 3
    var totalValuation: Decimal?; var totalMortgage: Decimal?; var totalEquity: Decimal?; var portfolioLtv: Decimal?
    var items: [PortfolioItem] = []
}
extension PropertyPortfolio: Decodable {
    init(from decoder: Decoder) throws {
        let f = try Fields(decoder)
        propertyCount = f.int("property_count") ?? 0; maxProperties = f.int("max_properties") ?? 3
        totalValuation = f.dec("total_valuation"); totalMortgage = f.dec("total_mortgage"); totalEquity = f.dec("total_equity"); portfolioLtv = f.dec("portfolio_ltv")
        items = f.list("items")
    }
}

/// POST /property/calculate. `results` is nil when no property is tracked yet.
struct PropertyCalculation: Equatable {
    var success = false
    var hasProperties = false
    var activePropertyId: String?
    var property: PropertyItem?
    var location: PropertyLocation?
    var hpiMeta: HpiMeta?
    var salesRecord: SalesRecord?
    var results: PropertyResults?
    var portfolio = PropertyPortfolio()
}
extension PropertyCalculation: Decodable {
    init(from decoder: Decoder) throws {
        let f = try Fields(decoder)
        success = f.bool("success") ?? false; hasProperties = f.bool("has_properties") ?? false; activePropertyId = f.str("active_property_id")
        property = f.obj("property"); location = f.obj("location"); hpiMeta = f.obj("hpi_meta"); salesRecord = f.obj("sales_record")
        results = f.obj("results"); portfolio = f.obj("portfolio") ?? PropertyPortfolio()
    }
}

/// GET /property/lookup/{postcode}.
struct PropertyLookupDetail: Equatable {
    var address = ""; var lastSoldPrice: Decimal?; var lastSoldDate: String?; var propertyType: String?; var tenure: String?
}
extension PropertyLookupDetail: Decodable {
    init(from decoder: Decoder) throws {
        let f = try Fields(decoder)
        address = f.str("address") ?? ""; lastSoldPrice = f.dec("last_sold_price"); lastSoldDate = f.str("last_sold_date")
        propertyType = f.str("property_type"); tenure = f.str("tenure")
    }
}
struct PropertyLookup: Equatable {
    var success = false
    var error: String?
    var postcode = ""
    var addresses: [String] = []
    var details: [String: PropertyLookupDetail] = [:]
    var uprns: [String] = []
    var district: String?
}
extension PropertyLookup: Decodable {
    init(from decoder: Decoder) throws {
        let f = try Fields(decoder)
        success = f.bool("success") ?? false; error = f.str("error"); postcode = f.str("postcode") ?? ""
        addresses = f.list("addresses"); uprns = f.list("uprns")
        details = (try? f.c.decodeIfPresent([String: PropertyLookupDetail].self, forKey: AnyKey("property_details"))) ?? [:]
        district = (f.obj("district_info") as PropertyDistrict?)?.district
    }
}
struct PropertyDistrict: Equatable { var district: String? }
extension PropertyDistrict: Decodable { init(from decoder: Decoder) throws { district = try Fields(decoder).str("district") } }

/// POST /property/{id}/sync-dashboard.
struct PropertySyncResult: Equatable { var success = false; var message = ""; var valuation: Decimal?; var mortgageBalance: Decimal?; var netEquity: Decimal? }
extension PropertySyncResult: Decodable {
    init(from decoder: Decoder) throws {
        let f = try Fields(decoder)
        success = f.bool("success") ?? false; message = f.str("message") ?? ""
        valuation = f.dec("valuation"); mortgageBalance = f.dec("mortgage_balance"); netEquity = f.dec("net_equity")
    }
}
