import Foundation
import SwiftUI

/// One signed-in mobile device (a refresh-token family) as listed by GET api/auth/devices.
struct SignedInDevice: Equatable, Identifiable {
    var id = ""; var deviceName = ""; var platform = ""
    var signedInAt: Date?; var lastUsedAt: Date?; var sessionExpiresAt: Date?
    var current = false
}
extension SignedInDevice: Decodable {
    init(from decoder: Decoder) throws {
        let f = try Fields(decoder)
        id = f.str("id") ?? ""; deviceName = f.str("device_name") ?? ""; platform = f.str("platform") ?? ""
        signedInAt = f.str("signed_in_at").flatMap(AuthDates.parse); lastUsedAt = f.str("last_used_at").flatMap(AuthDates.parse)
        sessionExpiresAt = f.str("session_expires_at").flatMap(AuthDates.parse); current = f.bool("current") ?? false
    }
}
struct SignedInDevices: Decodable, Equatable {
    var devices: [SignedInDevice] = []
    init(from decoder: Decoder) throws { devices = try Fields(decoder).list("devices") }
}

enum DevicesText {
    static func title(_ d: SignedInDevice) -> String { d.deviceName.trimmingCharacters(in: .whitespaces).isEmpty ? "Unnamed device" : d.deviceName }
    static func platformLabel(_ p: String) -> String {
        switch p.lowercased() { case "ios": return "iPhone / iPad"; case "android": return "Android"; case "": return "Unknown platform"; default: return p }
    }
    static func confirmTitle(_ d: SignedInDevice) -> String { d.current ? "Sign out of this device?" : "Sign out \"\(title(d))\"?" }
    static func confirmMessage(_ d: SignedInDevice) -> String {
        d.current ? "You will be signed out here and need to sign in again." : "That device will have to sign in again."
    }
    /// "4 Dec, 12:05" in the current year, "4 Dec 2027, 12:05" in any other year (the sign-in cap is up to a year away, so it
    /// must never read as a date in the past). nil in, nil out.
    static func endDate(_ d: Date?, now: Date = Date(), zone: TimeZone = .current) -> String? {
        guard let d else { return nil }
        var cal = Calendar(identifier: .gregorian); cal.timeZone = zone
        let sameYear = cal.component(.year, from: d) == cal.component(.year, from: now)
        let f = DateFormatter(); f.locale = Locale(identifier: "en_GB"); f.timeZone = zone
        f.dateFormat = sameYear ? "d MMM, HH:mm" : "d MMM yyyy, HH:mm"
        return f.string(from: d)
    }
    /// This device first, then most recently used.
    static func sorted(_ list: [SignedInDevice]) -> [SignedInDevice] {
        list.sorted { a, b in
            if a.current != b.current { return a.current }
            return (a.lastUsedAt ?? .distantPast) > (b.lastUsedAt ?? .distantPast)
        }
    }
}

enum DevicesPhase: Equatable { case loading, ready, failed(String) }

@MainActor final class DevicesViewModel: ObservableObject {
    @Published private(set) var phase: DevicesPhase = .loading
    @Published private(set) var devices: [SignedInDevice] = []
    @Published private(set) var busyId: String?
    @Published var message: String?
    private let repo: Repository
    private let onSignedOut: () -> Void

    init(repo: Repository, onSignedOut: @escaping () -> Void) { self.repo = repo; self.onSignedOut = onSignedOut }

    func load() async {
        do { devices = DevicesText.sorted(try await repo.devices()); phase = .ready }
        catch let e as ApiError { phase = .failed(e.message) }
        catch { phase = .failed(error.localizedDescription) }
    }

    /// Revokes one device. Revoking this device also signs out locally (the server already ended the session).
    func revoke(_ d: SignedInDevice) async {
        busyId = d.id; message = nil
        defer { busyId = nil }
        do {
            try await repo.revokeDevice(id: d.id)
            if d.current { onSignedOut(); return }
            devices.removeAll { $0.id == d.id }
        } catch let e as ApiError {
            if case .server(404, _) = e { devices.removeAll { $0.id == d.id }; message = "That device was already signed out." }
            else { message = e.message }
        } catch { message = error.localizedDescription }
    }
}
