import Foundation
#if canImport(UIKit)
import UIKit
#endif

/// A readable device name for the "Signed-in devices" list. `UIDevice.current.name` is just "iPhone" on iOS 16 and later,
/// so the name is built from the hardware identifier and the OS version: "iPhone 16 Pro (iOS 26.4)".
enum DeviceNaming {
    private static let models: [String: String] = [
        "iPhone13,1": "iPhone 12 mini", "iPhone13,2": "iPhone 12", "iPhone13,3": "iPhone 12 Pro", "iPhone13,4": "iPhone 12 Pro Max",
        "iPhone14,2": "iPhone 13 Pro", "iPhone14,3": "iPhone 13 Pro Max", "iPhone14,4": "iPhone 13 mini", "iPhone14,5": "iPhone 13",
        "iPhone14,6": "iPhone SE (3rd generation)", "iPhone14,7": "iPhone 14", "iPhone14,8": "iPhone 14 Plus",
        "iPhone15,2": "iPhone 14 Pro", "iPhone15,3": "iPhone 14 Pro Max", "iPhone15,4": "iPhone 15", "iPhone15,5": "iPhone 15 Plus",
        "iPhone16,1": "iPhone 15 Pro", "iPhone16,2": "iPhone 15 Pro Max",
        "iPhone17,1": "iPhone 16 Pro", "iPhone17,2": "iPhone 16 Pro Max", "iPhone17,3": "iPhone 16", "iPhone17,4": "iPhone 16 Plus", "iPhone17,5": "iPhone 16e",
    ]

    /// "iPhone 16 Pro" for a known identifier; otherwise the plain family ("iPhone", "iPad"), never a raw "iPhone99,9".
    static func modelName(machine: String?) -> String {
        let m = (machine ?? "").trimmingCharacters(in: .whitespaces)
        if let name = models[m] { return name }
        if m.hasPrefix("iPad") { return "iPad" }
        if m.hasPrefix("iPod") { return "iPod touch" }
        return "iPhone"
    }

    /// "26.4.1" becomes "26.4"; an empty or odd version is dropped.
    static func shortVersion(_ v: String?) -> String? {
        let parts = (v ?? "").split(separator: ".").prefix(2).map(String.init)
        guard let first = parts.first, Int(first) != nil else { return nil }
        return parts.joined(separator: ".")
    }

    /// `simulatorModel` is the simulated device's name (set by the simulator), used instead of the Mac's "arm64".
    static func display(machine: String?, simulatorModel: String? = nil, systemVersion: String?) -> String {
        let sim = (simulatorModel ?? "").trimmingCharacters(in: .whitespaces)
        let model = sim.isEmpty ? modelName(machine: machine) : sim
        guard let v = shortVersion(systemVersion) else { return AuthPolicy.deviceName(name: model, model: nil) }
        return AuthPolicy.deviceName(name: "\(model) (iOS \(v))", model: nil)
    }

    /// The name of this device, read from the system.
    static func current() -> String {
        var info = utsname(); uname(&info)
        let machine = withUnsafePointer(to: &info.machine) { $0.withMemoryRebound(to: CChar.self, capacity: Int(_SYS_NAMELEN)) { String(cString: $0) } }
        let env = ProcessInfo.processInfo.environment
        #if canImport(UIKit)
        let version = UIDevice.current.systemVersion
        #else
        let version = ProcessInfo.processInfo.operatingSystemVersionString
        #endif
        return display(machine: machine, simulatorModel: env["SIMULATOR_DEVICE_NAME"] ?? env["SIMULATOR_MODEL_IDENTIFIER"].map { modelName(machine: $0) }, systemVersion: version)
    }
}
