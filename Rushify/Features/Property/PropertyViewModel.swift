import Foundation

extension Repository {
    func propertyList() async throws -> PropertyList {
        try ApiClient.decode(try await api.send("GET", "api/property"))
    }
    func propertyCalculationCached(_ id: String) async -> Cached<PropertyCalculation>? { await cached("property_calc_\(id)") }
    /// Runs the live valuation (Land Registry HPI) for one home and keeps the answer for next time.
    func propertyCalculate(_ id: String?) async throws -> PropertyCalculation {
        let json: [String: Any] = ["property_id": id.map { $0 as Any } ?? NSNull()]
        let data = try await api.sendJSON("POST", "api/property/calculate", json: json)
        let calc: PropertyCalculation = try ApiClient.decode(data)
        if let key = calc.property?.id ?? id { await remember("property_calc_\(key)", data: data) }
        return calc
    }
    func propertySave(_ payload: [String: Any]) async throws -> PropertyList {
        try ApiClient.decode(try await api.sendJSON("POST", "api/property", json: payload))
    }
    func propertySetActive(_ id: String) async throws {
        try await api.sendJSON("POST", "api/property/active", json: ["active_property_id": id])
    }
    func propertyDelete(_ id: String) async throws -> PropertyList {
        try ApiClient.decode(try await api.send("DELETE", "api/property/\(id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id)"))
    }
    func propertyLookup(_ postcode: String) async throws -> PropertyLookup {
        let pc = PostcodeRules.compact(postcode)
        return try ApiClient.decode(try await api.send("GET", "api/property/lookup/\(pc)"))
    }
    func propertySyncDashboard(_ id: String) async throws -> PropertySyncResult {
        let r: PropertySyncResult = try ApiClient.decode(try await api.send("POST", "api/property/\(id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id)/sync-dashboard"))
        notifyChanged()      // the dashboard's net worth now includes this home
        return r
    }
}

enum PropertyPhase: Equatable {
    case loading
    case forbidden(String)
    case failed(String)
    case empty
    case ready
}

struct PropertyLookupUi: Equatable {
    var loading = false
    var result: PropertyLookup?
    var message: String?
    var failed = false
}

@MainActor
final class PropertyViewModel: ObservableObject {
    @Published private(set) var phase = PropertyPhase.loading
    @Published private(set) var list = PropertyList()
    @Published private(set) var calc: PropertyCalculation?
    @Published private(set) var calcAt: Date?
    @Published private(set) var refreshing = false
    @Published private(set) var staleError: String?          // a refresh failed but a saved copy is on screen
    @Published var mode = PropertyChartMode.historical
    @Published var portfolioMode = false
    @Published var overpayment = PropertyLimits.defaultOverpayment
    @Published private(set) var dashboardSync = DashboardSync()
    @Published private(set) var notice: String?                // failure of a switch / remove
    @Published private(set) var saving = false
    @Published private(set) var lookup = PropertyLookupUi()

    struct DashboardSync: Equatable { var syncing = false; var message: String?; var failed = false }

    private let repo: Repository
    private var loadTask: Task<Void, Never>?
    private var generation = 0

    init(repo: Repository) { self.repo = repo }

    var canAddHome: Bool { PropertyLimits.canAdd(count: list.properties.count) }
    var sim: OverpaymentSim? { calc.flatMap { OverpaymentSim.run($0, overpayment: Double(overpayment)) } }
    var activeId: String? { calc?.property?.id ?? list.activePropertyId ?? list.properties.first?.id }

    func load() {
        guard loadTask == nil else { return }
        loadTask = Task { [weak self] in await self?.reload(target: nil, showCached: true) }
    }

    /// Another screen changed data (a Holdings edit of the linked home, a sync): reload this screen's figures unless a reload is already running.
    func dataChanged() async {
        guard phase != .loading, !refreshing, loadTask != nil else { return }
        await reload(target: activeId, showCached: false)
    }

    /// "Sync Live Data" and pull to refresh.
    func refresh() async { await reload(target: activeId, showCached: false) }

    private func reload(target: String?, showCached: Bool) async {
        generation += 1
        let g = generation
        refreshing = true; staleError = nil
        defer { if g == generation { refreshing = false } }
        do {
            let l = try await repo.propertyList()
            guard g == generation else { return }
            list = l
            let ids = l.properties.compactMap(\.id)
            if ids.isEmpty { calc = nil; calcAt = nil; portfolioMode = false; phase = .empty; return }
            let id = [target, l.activePropertyId].compactMap { $0 }.first { ids.contains($0) } ?? ids[0]
            if showCached, calc == nil, let c = await repo.propertyCalculationCached(id), g == generation {
                calc = c.value; calcAt = c.fetchedAt; adoptOverpayment(c.value); phase = .ready
            }
            let c = try await repo.propertyCalculate(id)
            guard g == generation else { return }
            calc = c; calcAt = Date(); adoptOverpayment(c); phase = .ready
        } catch is CancellationError {
        } catch {
            guard g == generation else { return }
            fail(error)
        }
    }

    private func fail(_ error: Error) {
        switch PropertyMessages.kind(error) {
        case .forbidden: phase = .forbidden(PropertyMessages.text(error))
        default:
            if calc != nil { staleError = PropertyMessages.text(error) } else { phase = .failed(PropertyMessages.text(error)) }
        }
    }

    private func adoptOverpayment(_ c: PropertyCalculation) {
        if let o = c.property?.monthlyOverpayment, o > 0 { overpayment = NSDecimalNumber(decimal: o).intValue }
    }

    /// Switching home: tell the server which one is active, then show its figures.
    func switchHome(_ id: String) async {
        portfolioMode = false
        notice = nil
        do {
            try await repo.propertySetActive(id)
            await reload(target: id, showCached: false)
        } catch { notice = "Could not switch home: \(PropertyMessages.text(error))" }
    }

    func setOverpayment(_ v: Int) { overpayment = max(0, v) }

    /// Saves a new or edited home. Returns the problem text, or nil when it worked.
    func save(_ form: PropertyForm) async -> String? {
        guard let payload = form.payload() else { return "Fix the highlighted fields first." }
        saving = true; defer { saving = false }
        do {
            let l = try await repo.propertySave(payload)
            list = l
            repo.notifyChanged()     // the server also updates the linked Holdings line (and the dashboard cache), so those screens reload
            await reload(target: form.id, showCached: false)
            return nil
        } catch { return "Failed to save property: \(PropertyMessages.text(error))" }
    }

    /// Removes a home (and the dashboard copy, server side). Returns the problem text, or nil.
    func remove(_ id: String) async -> String? {
        do {
            _ = try await repo.propertyDelete(id)
            repo.notifyChanged()
            await reload(target: nil, showCached: false)
            return nil
        } catch { notice = "Failed to remove property: \(PropertyMessages.text(error))"; return notice }
    }

    func syncToDashboard() async {
        guard let id = calc?.property?.id, !dashboardSync.syncing else { return }
        dashboardSync = DashboardSync(syncing: true)
        do {
            let r = try await repo.propertySyncDashboard(id)
            dashboardSync = DashboardSync(message: r.message.isEmpty ? "Synced to dashboard successfully!" : r.message)
        } catch { dashboardSync = DashboardSync(message: "Failed to sync to dashboard: \(PropertyMessages.text(error))", failed: true) }
    }

    func dismissNotice() { notice = nil }

    // MARK: Postcode lookup (inside the add/edit form)

    func findAddresses(_ postcode: String) async {
        let pc = postcode.trimmingCharacters(in: .whitespaces)
        guard PostcodeRules.isValid(pc) else {
            lookup = PropertyLookupUi(message: pc.isEmpty ? "Enter a postcode first." : "That is not a valid UK postcode.", failed: true); return
        }
        lookup = PropertyLookupUi(loading: true)
        do {
            let r = try await repo.propertyLookup(pc)
            lookup = PropertyLookupUi(result: r.success ? r : nil, message: PropertyMessages.lookupResultText(r), failed: !r.success)
        } catch {
            lookup = PropertyLookupUi(message: PropertyMessages.text(error), failed: true)
        }
    }
    func resetLookup() { lookup = PropertyLookupUi() }
}
