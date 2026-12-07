import Foundation

struct LightyearSyncUi: Equatable { var syncing = false; var message: String?; var failed = false }

enum LightyearMessages {
    static let connectOnWeb = "Connect Lightyear on the web (Settings → Keys). Linking needs the browser and stays there by design."
    static let needsReconnect = "Lightyear needs reconnecting. Do it on the web (Settings → Keys), then sync here."
    static let limitNote = "Refreshed daily at 21:00 (London). Manual syncs are limited to 3 per rolling 24 hours."

    static func synced(_ c: LightyearSyncCounts) -> String {
        "Synced \(Fmt.plural(c.accounts, "account")), \(Fmt.plural(c.holdings, "holding")) and \(Fmt.plural(c.balances, "balance"))."
    }
    static func buttonTitle(remaining: Int, max: Int = 3) -> String { "Sync Lightyear (\(remaining) of \(max) left today)" }
    static func statusLabel(_ s: LightyearStatus?) -> String {
        guard let s else { return "Not set" }
        if s.status == "needs_reconnect" { return "Needs reconnect" }
        return s.connected && s.status == "connected" ? "Connected" : "Not connected"
    }
}

func lightyearIsConnected(_ s: LightyearStatus?) -> Bool { s?.connected == true && s?.status == "connected" }
func lightyearRemaining(_ s: LightyearStatus?) -> Int { s?.manualSync?.remaining ?? 3 }
func lightyearCanSync(_ s: LightyearStatus?) -> Bool { lightyearIsConnected(s) && lightyearRemaining(s) > 0 }

@MainActor
final class LightyearViewModel: ObservableObject {
    @Published private(set) var state = LoadState<LightyearStatus>()
    @Published private(set) var sync = LightyearSyncUi()
    private let repo: Repository
    private var loadTask: Task<Void, Never>?

    init(repo: Repository) { self.repo = repo }

    /// Only reads status. There is no refresh-on-open sync for Lightyear: the server syncs daily and allows 3 manual syncs per 24 h.
    func load() {
        guard loadTask == nil else { return }
        loadTask = Task { [weak self] in
            guard let self else { return }
            if let c = await self.repo.lightyearCached() { self.state.data = c }
            await self.refresh()
        }
    }

    func refresh() async {
        state.loading = true
        do { state = LoadState(data: try await repo.lightyear()) }
        catch is CancellationError { state.loading = false }
        catch { state.loading = false; state.error = (error as? ApiError)?.message ?? error.localizedDescription }
    }

    @discardableResult
    func syncNow(onDone: @escaping () -> Void = {}) -> Task<Void, Never>? {
        if sync.syncing || !lightyearCanSync(state.data?.value) { return nil }
        sync = LightyearSyncUi(syncing: true)
        return Task { [weak self] in
            guard let self else { return }
            do {
                let r = try await self.repo.lightyearSyncNow()
                self.sync = LightyearSyncUi(message: r.sync.map(LightyearMessages.synced) ?? "Lightyear updated.")
                onDone()
                await self.refresh()
            } catch is CancellationError {
                self.sync = LightyearSyncUi()
            } catch {
                self.sync = LightyearSyncUi(message: Self.failureText(error), failed: true)
                await self.refresh()
            }
        }
    }

    static func failureText(_ error: Error) -> String {
        switch error as? ApiError {
        case .quotaReached(let m)?: return "Daily manual sync limit reached. \(m)"
        case .syncRunning(let m)?: return m.localizedCaseInsensitiveContains("reconnect") ? LightyearMessages.needsReconnect : m
        case let e?: return "Lightyear sync failed: \(e.message)"
        case nil: return "Lightyear sync failed: \(error.localizedDescription)"
        }
    }
}
