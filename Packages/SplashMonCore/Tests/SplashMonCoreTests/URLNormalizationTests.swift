import XCTest

@testable import SplashMonCore

/// Port of the normalize_url assertions from upstream tests/test_client.py.
final class URLNormalizationTests: XCTestCase {
    func testNormalizeURL() throws {
        let bare = try normalizeURL("127.0.0.1:8000")
        XCTAssertEqual(bare.base, "http://127.0.0.1:8000")
        XCTAssertEqual(bare.label, "127.0.0.1:8000")

        let trailingSlash = try normalizeURL("http://host:9000/")
        XCTAssertEqual(trailingSlash.base, "http://host:9000")
        XCTAssertEqual(trailingSlash.label, "host:9000")

        let https = try normalizeURL("https://host")
        XCTAssertEqual(https.base, "https://host")
        XCTAssertEqual(https.label, "host")

        // Paths are stripped: Splash serves /status at the root only.
        let withPath = try normalizeURL("http://host:8000/some/path")
        XCTAssertEqual(withPath.base, "http://host:8000")
    }

    func testRejectsBadSchemes() {
        XCTAssertThrowsError(try normalizeURL("ftp://host"))
        XCTAssertThrowsError(try normalizeURL("unix:/tmp/splash.sock"))
        XCTAssertThrowsError(try normalizeURL(""))
    }
}