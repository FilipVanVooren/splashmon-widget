import XCTest

@testable import SplashMonCore

/// Port of upstream tests/test_demo.py.
final class DemoFeedTests: XCTestCase {
    func testDemoSnapshotsAreWellformed() async throws {
        let source = DemoSource(count: 2, seed: 7)
        let first = await source.poll()
        XCTAssertEqual(first.count, 2)
        for snap in first {
            XCTAssertTrue(snap.online)
            XCTAssertTrue(snap.engine.ready)
            XCTAssertNotNil(snap.model)
            XCTAssertGreaterThanOrEqual(snap.engine.decodeTokensTotal, 0)
            for session in snap.sessions {
                XCTAssertTrue(activePhases.contains(session.phase))
                XCTAssertGreaterThan(session.promptTokens, 0)
                if let maxNew = session.maxNewTokens {
                    XCTAssertLessThanOrEqual(session.generatedTokens, maxNew)
                }
            }
        }
    }

    func testDemoTotalsNeverDecrease() async throws {
        let source = DemoSource(count: 1, seed: 3)
        var previous: Int?
        for _ in 0..<6 {
            let snapshots = await source.poll()
            let snap = try XCTUnwrap(snapshots.first)
            try await Task.sleep(nanoseconds: 50_000_000)
            if let previous {
                XCTAssertGreaterThanOrEqual(snap.engine.decodeTokensTotal, previous)
            }
            previous = snap.engine.decodeTokensTotal
        }
    }

    func testDemoSessionCompletesDeterministically() async throws {
        /// A session one token from its limit must finish on the next poll.
        let source = DemoSource(count: 1, seed: 5)
        let servers = await source.servers
        let server = servers[0]
        var session = DemoSession(now: Date().timeIntervalSince1970, rng: &server.rng)
        session.phase = "decode"
        session.promptProcessed = session.promptTokens
        session.generatedTokens = session.maxNewTokens - 1
        server.sessions.append(session)

        let before = server.completed
        let snapshots = await source.poll()
        let snap = try XCTUnwrap(snapshots.first)
        XCTAssertEqual(snap.totals.completed, before + 1)
        XCTAssertFalse(snap.sessions.contains { $0.id == session.id })
    }

    func testDemoSessionsReachPrefillAndDecode() async throws {
        let source = DemoSource(count: 1, seed: 11)
        var seenPhases = Set<String>()
        for _ in 0..<30 {
            let snapshots = await source.poll()
            for snap in snapshots {
                seenPhases.formUnion(snap.sessions.map(\.phase))
            }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertFalse(seenPhases.isDisjoint(with: ["prefill", "decode"]))
    }
}