#if DEBUG
import Foundation

/// Stateful stand-in for GET api/auth/devices and DELETE api/auth/devices/{id} in UI-test mode, so revoking a device
/// removes it from the list. Scenarios: default (this iPhone and a Pixel), `devices_single` (only this device),
/// `devices_empty` (none), `devices_error` (500), `devices_gone` (DELETE answers 404, as if revoked elsewhere).
final class DeviceFixtureStore {
    static let shared = DeviceFixtureStore()
    private let lock = NSLock()
    private var devices: [[String: Any]] = DeviceFixtureStore.seed(UITestMode.scenario)

    static func seed(_ scenario: String?) -> [[String: Any]] {
        let this: [String: Any] = ["id": "fam-this", "device_name": "Test iPhone", "platform": "ios", "signed_in_at": "2026-12-01T09:00:00Z",
                                   "last_used_at": "2026-12-09T08:30:00Z", "session_expires_at": "2027-11-26T09:00:00Z", "current": true]
        let other: [String: Any] = ["id": "fam-pixel", "device_name": "Pixel 8", "platform": "android", "signed_in_at": "2026-11-10T18:00:00Z",
                                    "last_used_at": "2026-12-05T12:00:00Z", "session_expires_at": "2027-11-05T18:00:00Z", "current": false]
        switch scenario {
        case "devices_empty": return []
        case "devices_single": return [this]
        default: return [other, this]
        }
    }

    func respond(method: String, path: String) -> (status: Int, data: Data)? {
        lock.lock(); defer { lock.unlock() }
        if UITestMode.scenario == "devices_error" { return (500, Data(#"{"detail":"Device service unavailable"}"#.utf8)) }
        if method == "GET", path == "/api/auth/devices" {
            return (200, (try? JSONSerialization.data(withJSONObject: ["devices": devices])) ?? Data())
        }
        if method == "DELETE", path.hasPrefix("/api/auth/devices/") {
            let id = String(path.dropFirst("/api/auth/devices/".count))
            if UITestMode.scenario == "devices_gone" { devices.removeAll { $0["id"] as? String == id }; return (404, Data(#"{"detail":"Device not found"}"#.utf8)) }
            guard devices.contains(where: { $0["id"] as? String == id }) else { return (404, Data(#"{"detail":"Device not found"}"#.utf8)) }
            devices.removeAll { $0["id"] as? String == id }
            return (200, Data(#"{"ok":true}"#.utf8))
        }
        return nil
    }
}
#endif
