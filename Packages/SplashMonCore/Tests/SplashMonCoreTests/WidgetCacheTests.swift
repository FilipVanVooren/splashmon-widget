import XCTest

@testable import SplashMonCore

/// The App Group hand-off format: build → write → read → render inputs.
final class WidgetCacheTests: XCTestCase {
    private var directory: URL!
    private var store: WidgetCacheStore!

    override func setUp() {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("WidgetCacheTests-\(UUID().uuidString)", isDirectory: true)
        store = WidgetCacheStore(directory: directory)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
    }

    private func snapshots(now: Double) -> [ServerSnapshot] {
        var online = StatusParser.parse(
            url: "http://a:8000", label: "a", payload: fullPayload(), now: now)
        var offline = ServerSnapshot(
            url: "http://b:8000", label: "b", fetchedAt: now, online: false, error: "timeout")
        // Give the online snapshot two sessions with distinct ages.
        online.sessions = [
            SessionInfo(id: "aaaa1111bbbb2222", phase: "decode", ageMs: 900),
            SessionInfo(id: "cccc3333dddd4444", phase: "queued", ageMs: 100),
        ]
        offline.sessions = []
        return [online, offline]
    }

    func testRoundTrip() throws {
        let now = 1_750_000_000.0
        let snaps = snapshots(now: now)
        let histories: [String: ServerHistory] = [:]
        let cache = FleetCache.make(snapshots: snaps, histories: histories, now: now)

        // Aggregate mirrors the TUI status bar: online sum only.
        XCTAssertEqual(cache.aggregate.totalCount, 2)
        XCTAssertEqual(cache.aggregate.onlineCount, 1)
        XCTAssertEqual(cache.aggregate.totalDecodeTPS ?? -1, 380.0)

        try store.write(cache)
        let loaded = try XCTUnwrap(store.read())
        XCTAssertEqual(loaded, cache)

        let a = try XCTUnwrap(loaded.servers.first { $0.url == "http://a:8000" })
        XCTAssertEqual(a.decodeTPSLive ?? -1, 380.0)  // engine avg without history
        XCTAssertEqual(a.sessions.count, 2)
        XCTAssertEqual(a.sessions[0].ageMs, 900)  // oldest first
        let b = try XCTUnwrap(loaded.servers.first { $0.url == "http://b:8000" })
        XCTAssertFalse(b.online)
        XCTAssertEqual(b.error, "timeout")
    }

    func testHistoriesContributeSparksAndLiveRates() throws {
        let now = 100.0
        let store2 = HistoryStore()
        var first = StatusParser.parse(
            url: "http://a:8000", label: "a", payload: fullPayload(), now: now)
        first.fetchedAt = now
        store2.observeAll([first])

        var bumped = fullPayload()
        var metrics = bumped["metrics"] as! [String: Any]
        metrics["decode_output_tokens"] = 1_800
        metrics["prefill_input_tokens"] = 9_000
        bumped["metrics"] = metrics
        var second = StatusParser.parse(url: "http://a:8000", label: "a", payload: bumped, now: now + 2)
        second.fetchedAt = now + 2
        store2.observeAll([second])

        let cache = FleetCache.make(
            snapshots: [second], histories: store2.allHistories(), now: now + 2)
        let entry = try XCTUnwrap(cache.servers.first)
        XCTAssertEqual(entry.decodeTPSLive ?? -1, 400.0)  // delta-derived live rate
        XCTAssertEqual(entry.prefillTPSLive ?? -1, 2_000.0)
        XCTAssertEqual(entry.decodeSpark.count, 2)
        XCTAssertEqual(entry.decodeSpark.last ?? -1, 400.0)
        XCTAssertEqual(entry.decodeTPSAvg ?? -1, 380.0)
    }

    func testFreshnessWindow() throws {
        let cache = FleetCache(updatedAt: 1000, servers: [], aggregate: FleetAggregate())
        XCTAssertTrue(store.isFresh(cache, now: 1100))       // 100 s old
        XCTAssertTrue(store.isFresh(cache, now: 1120))       // boundary
        XCTAssertFalse(store.isFresh(cache, now: 1121))      // stale
        XCTAssertEqual(store.age(of: cache, now: 999), 0)    // clock skew guard
    }

    func testOverwriteKeepsLatest() throws {
        let first = FleetCache(updatedAt: 1, servers: [], aggregate: FleetAggregate())
        let second = FleetCache(
            updatedAt: 2,
            servers: [ServerCache(url: "http://x", label: "x")],
            aggregate: FleetAggregate(totalCount: 1))
        try store.write(first)
        try store.write(second)
        let loaded = try XCTUnwrap(store.read())
        XCTAssertEqual(loaded.updatedAt, 2)
        XCTAssertEqual(loaded.servers.count, 1)
    }

    func testReadMissingOrCorruptReturnsNil() throws {
        XCTAssertNil(store.read())
        try Data("not json".utf8).write(to: store.fileURL)
        XCTAssertNil(store.read())
    }

    func testSparkAndSessionCaps() throws {
        var snapshot = StatusParser.parse(
            url: "http://a:8000", label: "a", payload: fullPayload())
        let history = ServerHistory(url: snapshot.url)
        for index in 0..<(ServerHistory.capacity + 10) {
            snapshot.fetchedAt = Double(index)
            history.observe(snapshot)
        }
        var manySessions: [SessionInfo] = []
        for index in 0..<(ServerCache.sessionCap + 5) {
            manySessions.append(SessionInfo(id: String(format: "%016x", index), phase: "decode"))
        }
        snapshot.sessions = manySessions

        let cache = FleetCache.make(
            snapshots: [snapshot], histories: [snapshot.url: history],
            now: Double(ServerHistory.capacity + 10))
        let entry = try XCTUnwrap(cache.servers.first)
        XCTAssertEqual(entry.decodeSpark.count, ServerCache.sparkCap)
        XCTAssertEqual(entry.sessions.count, ServerCache.sessionCap)
    }
}