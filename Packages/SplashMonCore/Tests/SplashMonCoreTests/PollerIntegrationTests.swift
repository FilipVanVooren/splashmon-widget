import XCTest

@testable import SplashMonCore

/// Port of upstream tests/test_client.py polling behaviour, exercised against
/// a real loopback stub server.
final class PollerIntegrationTests: XCTestCase {
    private var server: StubStatusServer?

    override func tearDown() {
        server?.stop()
        server = nil
    }

    private func startStub(payload: [String: Any]? = nil, requireKey: String? = nil)
        throws -> StubStatusServer
    {
        let stub = try StubStatusServer()
        if let payload {
            stub.payloadData = try JSONSerialization.data(withJSONObject: payload)
        }
        stub.requireKey = requireKey
        try stub.start()
        server = stub
        return stub
    }

    func testPollParsesStatus() async throws {
        let stub = try startStub(payload: fullPayload())
        let port = try XCTUnwrap(stub.port)
        let client = try SplashScreen(urls: ["127.0.0.1:\(port)"])
        let snapshots = await client.poll()
        XCTAssertEqual(snapshots.count, 1)
        let snap = try XCTUnwrap(snapshots.first)
        XCTAssertTrue(snap.online)
        XCTAssertTrue(snap.engine.ready)
        XCTAssertEqual(snap.instance.model, "TestModel-Q4")
        XCTAssertEqual(snap.sessions.count, 2)
    }

    func testPollRequiresAPIKey() async throws {
        let stub = try startStub(payload: fullPayload(), requireKey: "secret")
        let port = try XCTUnwrap(stub.port)

        let anonymous = try SplashScreen(urls: ["127.0.0.1:\(port)"])
        let anonymousSnapshots = await anonymous.poll()
        let noKeySnap = try XCTUnwrap(anonymousSnapshots.first)
        XCTAssertFalse(noKeySnap.online)
        XCTAssertTrue(noKeySnap.error?.contains("unauthorized") == true)

        let authorized = try SplashScreen(urls: ["127.0.0.1:\(port)"], apiKey: "secret")
        let authorizedSnapshots = await authorized.poll()
        let keySnap = try XCTUnwrap(authorizedSnapshots.first)
        XCTAssertTrue(keySnap.online)
    }

    func testPollConnectionRefusedIsOffline() async throws {
        // Port 1 on loopback: nothing listens there.
        let client = try SplashScreen(urls: ["127.0.0.1:1"])
        let snapshots = await client.poll()
        let snap = try XCTUnwrap(snapshots.first)
        XCTAssertFalse(snap.online)
        let error = snap.error ?? ""
        XCTAssertTrue(
            error.contains("refused") || error.contains("unreachable"),
            "unexpected error: \(error)")
    }

    func testMultiServerPoll() async throws {
        let stub = try startStub(payload: fullPayload())
        let port = try XCTUnwrap(stub.port)
        let client = try SplashScreen(urls: ["127.0.0.1:\(port)", "127.0.0.1:\(port)"])
        let snapshots = await client.poll()
        XCTAssertEqual(snapshots.count, 2)
        let count = await client.serverCount
        XCTAssertEqual(count, 2)
    }

    func testInvalidURLIsRejectedAtInit() {
        XCTAssertThrowsError(try SplashScreen(urls: ["not a url at all !!"]))
    }
}