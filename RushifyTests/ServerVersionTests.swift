import XCTest
@testable import Rushify

final class ServerVersionTests: XCTestCase {
    private func health(_ v: String) -> Health { var h = Health(); h.version = v; return h }

    func testLoadedShowsLabelledServerVersion() {
        let s = ServerVersion.from(.success(health("0.4.3")))
        XCTAssertEqual(s, .loaded("0.4.3")); XCTAssertEqual(s.line, "Server v0.4.3")
        XCTAssertEqual(s.loginLine(url: "https://x.example"), "https://x.example · Server v0.4.3")
    }
    func testLeadingVAndWhitespaceAreNormalised() {
        XCTAssertEqual(ServerVersion.from(.success(health(" v0.4.3 "))).line, "Server v0.4.3")
        XCTAssertEqual(ServerVersion.from(.success(health("V1.0"))).line, "Server v1.0")
        XCTAssertEqual(ServerVersion.clean("vnext"), "vnext", "only a v before a digit is dropped")
    }
    func testEmptyOrBlankVersionIsUnavailable() {
        XCTAssertEqual(ServerVersion.from(.success(health(""))), .unavailable)
        XCTAssertEqual(ServerVersion.from(.success(health("   "))), .unavailable)
        XCTAssertEqual(ServerVersion.loaded("  ").line, "Server version unavailable")
        XCTAssertEqual(ServerVersion.unavailable.line, "Server version unavailable")
    }
    func testFailureIsUnavailable() {
        let s = ServerVersion.from(.failure(URLError(.notConnectedToInternet)))
        XCTAssertEqual(s, .unavailable)
        XCTAssertEqual(s.loginLine(url: "http://10.0.0.2:8040"), "http://10.0.0.2:8040 · Server version unavailable")
    }
    func testLoadingShowsOnlyTheAddress() {
        XCTAssertNil(ServerVersion.loading.line)
        XCTAssertEqual(ServerVersion.loading.loginLine(url: "https://x"), "https://x")
        XCTAssertEqual(ServerVersion.loading.loginLine(url: nil), "")
    }
    func testAppLineIsNeverTheServerVersion() {
        XCTAssertEqual(ServerVersion.appLine(version: "1.0", build: "7"), "Rushify for iOS 1.0 (7)")
        XCTAssertEqual(ServerVersion.appLine(version: "1.0", build: nil), "Rushify for iOS 1.0")
        XCTAssertEqual(ServerVersion.appLine(version: nil, build: " "), "Rushify for iOS ?")
        XCTAssertFalse(ServerVersion.appLine(version: "1.0", build: "7").contains("Server"))
    }
    func testRealHealthFixtureDecodesToAVersion() throws {
        let h: Health = try ApiClient.decode(Data(#"{"status":"ok","app":"rushify","version":"0.4.3"}"#.utf8))
        XCTAssertEqual(ServerVersion.from(.success(h)).line, "Server v0.4.3")
        let none: Health = try ApiClient.decode(Data(#"{"status":"ok"}"#.utf8))
        XCTAssertEqual(ServerVersion.from(.success(none)), .unavailable)
    }
}
