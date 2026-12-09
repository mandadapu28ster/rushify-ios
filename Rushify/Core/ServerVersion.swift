import Foundation

/// How the app and the server versions are shown, so the two numbers can never be mistaken for each other:
/// the app's version is always "Rushify for iOS x (build)", the server's is always "Server vx".
enum ServerVersion: Equatable {
    case loading
    case loaded(String)      // the raw version string from GET api/health
    case unavailable         // the health call failed or returned no version

    static let unavailableText = "Server version unavailable"

    /// A request result becomes a state: a failure or a blank version is "unavailable".
    static func from(_ result: Result<Health, Error>) -> ServerVersion {
        guard case .success(let h) = result else { return .unavailable }
        let v = clean(h.version)
        return v.isEmpty ? .unavailable : .loaded(v)
    }

    /// Trims, and drops a leading "v" so "v0.4.3" and "0.4.3" both read "Server v0.4.3".
    static func clean(_ raw: String) -> String {
        var v = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if v.lowercased().hasPrefix("v"), v.dropFirst().first?.isNumber == true { v.removeFirst() }
        return v
    }

    /// "Server v0.4.3", "Server version unavailable", or nil while it is still loading.
    var line: String? {
        switch self {
        case .loading: return nil
        case .loaded(let v): let c = Self.clean(v); return c.isEmpty ? Self.unavailableText : "Server v\(c)"
        case .unavailable: return Self.unavailableText
        }
    }

    /// Login: "<server url> · Server v0.4.3". While loading only the address shows.
    func loginLine(url: String?) -> String {
        [url, line].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// More footer, first line: "Rushify for iOS 1.0 (7)".
    static func appLine(version: String?, build: String?) -> String {
        let v = (version ?? "").trimmingCharacters(in: .whitespaces), b = (build ?? "").trimmingCharacters(in: .whitespaces)
        let ver = v.isEmpty ? "?" : v
        return b.isEmpty ? "Rushify for iOS \(ver)" : "Rushify for iOS \(ver) (\(b))"
    }
}
