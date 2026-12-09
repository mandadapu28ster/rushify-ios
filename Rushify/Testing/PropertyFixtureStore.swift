import Foundation

#if DEBUG
/// In-memory stand-in for the /property endpoints in UI-test mode, so adding, editing, switching and removing homes behave like the
/// real server within one app launch. Figures in /property/calculate come from the canned `POST_api_property_calculate.json`
/// (generated with the backend's own equity engine); only the home itself and the portfolio list follow the store.
final class PropertyFixtureStore {
    static let shared = PropertyFixtureStore()

    private let lock = NSLock()
    private var props: [[String: Any]] = []
    private var active: String?
    private var seeded = false
    private var nextNumber = 1

    private static let seeds: [[String: Any]] = [
        home("home-1", "My Home", "SW1A 2AA", "10 Downing Street London", "10033555914", "semi-detached", 350000, "2022-01", 35000, 25, 4.5, 200),
        home("home-2", "Buy to Let", "OX11 6GS", "4 Station Road Didcot", nil, "terraced", 240000, "2020-06", 60000, 30, 3.9, 0),
        home("home-3", "Flat Three", "M1 1AE", "Flat 3 Piccadilly Court Manchester", nil, "flat", 180000, "2023-03", 18000, 35, 5.1, 0),
    ]

    private static func home(_ id: String, _ name: String, _ pc: String, _ addr: String, _ uprn: String?, _ type: String, _ price: Double,
                             _ date: String, _ dep: Double, _ term: Int, _ rate: Double, _ over: Double) -> [String: Any] {
        ["id": id, "name": name, "postcode": pc, "address_line": addr, "uprn": uprn.map { $0 as Any } ?? NSNull(), "property_type": type,
         "purchase_price": price, "purchase_date": date, "deposit": dep, "mortgage_term_years": term, "annual_interest_rate": rate,
         "monthly_overpayment": over, "is_interest_only": false, "chimnie_api_key": NSNull()]
    }

    private func seedIfNeeded() {
        guard !seeded else { return }
        seeded = true
        switch UITestMode.scenario {
        case "property_empty": props = []
        case "property_three": props = Self.seeds
        default: props = [Self.seeds[0]]
        }
        active = props.first?["id"] as? String
        nextNumber = 10
    }

    private static func json(_ status: Int, _ obj: Any) -> (status: Int, data: Data) {
        (status, (try? JSONSerialization.data(withJSONObject: obj)) ?? Data())
    }
    private static func detail(_ status: Int, _ text: String) -> (status: Int, data: Data) { json(status, ["detail": text]) }

    private func listPayload() -> [String: Any] { ["active_property_id": active.map { $0 as Any } ?? NSNull(), "properties": props] }

    func respond(method: String, path: String, body: String) -> (status: Int, data: Data)? {
        lock.lock(); defer { lock.unlock() }
        seedIfNeeded()
        let scenario = UITestMode.scenario ?? ""
        if scenario == "property_forbidden" { return Self.detail(403, PropertyMessages.notEnabled) }
        let parts = path.split(separator: "/").map(String.init)          // ["api", "property", ...]
        let rest = Array(parts.dropFirst(2))
        let obj = (try? JSONSerialization.jsonObject(with: Data(body.utf8))) as? [String: Any] ?? [:]

        switch (method, rest.count, rest.first ?? "") {
        case ("GET", 0, _):
            return scenario == "property_error" ? Self.detail(500, "Property service unavailable") : Self.json(200, listPayload())
        case ("POST", 0, _):
            if scenario == "property_savefail" { return Self.detail(400, "Could not save property.") }
            return save(obj)
        case ("POST", 1, "active"):
            if let id = obj["active_property_id"] as? String, props.contains(where: { $0["id"] as? String == id }) { active = id }
            return Self.json(200, ["success": true, "active_property_id": active as Any])
        case ("POST", 1, "calculate"):
            if scenario == "property_error" { return Self.detail(500, "Property service unavailable") }
            return calculate(requested: obj["property_id"] as? String)
        case ("GET", 2, "lookup"):
            return lookup(rest[1])
        case ("POST", 2, _) where rest[1] == "sync-dashboard":
            if scenario == "property_syncfail" { return Self.detail(500, "Dashboard sync failed.") }
            let name = props.first { $0["id"] as? String == rest[0] }?["name"] as? String ?? "property"
            return Self.json(200, ["success": true, "message": "Successfully synced \(name) to your dashboard.", "property_id": rest[0],
                                   "valuation": 402535.0, "mortgage_balance": 267141.07, "net_equity": 135393.93])
        case ("DELETE", 1, _):
            guard props.contains(where: { $0["id"] as? String == rest[0] }) else { return Self.detail(404, "Property not found") }
            props.removeAll { $0["id"] as? String == rest[0] }
            if !props.contains(where: { $0["id"] as? String == active }) { active = props.first?["id"] as? String }
            return Self.json(200, listPayload())
        default: return nil
        }
    }

    private func save(_ p: [String: Any]) -> (status: Int, data: Data) {
        var item = p
        if let id = p["id"] as? String, let i = props.firstIndex(where: { $0["id"] as? String == id }) {
            props[i] = item
        } else {
            guard props.count < 3 else { return Self.detail(400, "Maximum limit of 3 properties reached. Remove one before adding another.") }
            let id = "home-\(nextNumber)"; nextNumber += 1
            item["id"] = id
            if item["chimnie_api_key"] == nil { item["chimnie_api_key"] = NSNull() }
            props.append(item)
            if props.count == 1 { active = id }
        }
        return Self.json(200, listPayload())
    }

    private func calculate(requested: String?) -> (status: Int, data: Data) {
        guard var calc = (UITestMode.scenario.flatMap { _ in FixtureURLProtocol.fixtureData("POST_api_property_calculate") })
                .flatMap({ try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }) else { return Self.detail(500, "No calculate fixture") }
        guard !props.isEmpty else {
            return Self.json(200, ["success": true, "has_properties": false, "active_property_id": NSNull(), "property": NSNull(), "location": NSNull(),
                                   "hpi_meta": NSNull(), "sales_record": NSNull(), "results": NSNull(),
                                   "portfolio": ["property_count": 0, "max_properties": 3, "total_valuation": 0, "total_mortgage": 0, "total_equity": 0, "portfolio_ltv": 0, "items": []] as [String: Any]])
        }
        let chosen = props.first { $0["id"] as? String == requested } ?? props.first { $0["id"] as? String == active } ?? props[0]
        calc["property"] = chosen
        calc["active_property_id"] = chosen["id"]
        let s = ((calc["results"] as? [String: Any])?["summary"] as? [String: Any]) ?? [:]
        let n = Double(props.count)
        func v(_ k: String) -> Double { (s[k] as? Double) ?? Double(s[k] as? Int ?? 0) }
        calc["portfolio"] = [
            "property_count": props.count, "max_properties": 3,
            "total_valuation": v("current_valuation") * n, "total_mortgage": v("current_mortgage_balance") * n,
            "total_equity": v("current_equity") * n, "portfolio_ltv": v("current_ltv"),
            "items": props.map { ["id": $0["id"] as Any, "name": $0["name"] as Any, "postcode": $0["postcode"] as Any, "uprn": $0["uprn"] as Any,
                                  "valuation": v("current_valuation"), "mortgage": v("current_mortgage_balance"), "equity": v("current_equity"), "ltv": v("current_ltv")] },
        ] as [String: Any]
        return Self.json(200, calc)
    }

    /// SW1A 2AA has 2 addresses and sales; M1 1AE has 9 addresses (to exercise the short list and filter); RL1 1RL is rate limited; NF1 1NF has nothing; anything else is a lookup that failed upstream.
    private func lookup(_ postcode: String) -> (status: Int, data: Data) {
        switch postcode.uppercased() {
        case "SW1A2AA": return FixtureURLProtocol.fixtureData("GET_api_property_lookup_SW1A2AA").map { (200, $0) } ?? Self.detail(500, "No lookup fixture")
        case "M11AE":
            let streets = (1...9).map { "\($0) High Street Manchester" }
            return Self.json(200, ["success": true, "postcode": "M1 1AE", "addresses": streets, "property_details": [String: Any](),
                                   "uprns": (1...9).map { "20000000000\($0)" }, "district_info": NSNull()])
        case "RL11RL": return Self.detail(429, PropertyMessages.tooManyLookups)
        case "NF11NF": return Self.json(200, ["success": true, "postcode": "NF1 1NF", "addresses": [], "property_details": [String: Any](), "uprns": [], "district_info": NSNull()])
        default: return Self.json(200, ["success": false, "error": "Postcode '\(postcode)' not found in UK database"])
        }
    }
}
#endif
