import XCTest

@testable import SplashMonCore

/// Port of upstream tests/test_types.py.
final class StatusParserTests: XCTestCase {
    private func snapshot(_ payload: [String: Any]? = nil) -> ServerSnapshot {
        StatusParser.parse(
            url: "http://test:8000", label: "test:8000", payload: payload ?? fullPayload())
    }

    func testEngineFacts() {
        let engine = snapshot().engine
        XCTAssertTrue(engine.ready)
        XCTAssertEqual(engine.thermal, "fair")
        XCTAssertEqual(engine.pressure, "nominal")
        XCTAssertEqual(engine.decodeTPS ?? -1, 380.0)
        XCTAssertEqual(engine.prefillTPS ?? -1, 7_000.0)
        XCTAssertEqual(engine.decodeTokensTotal, 1_000)
        XCTAssertEqual(engine.draftAcceptance ?? -1, 0.87)
        XCTAssertEqual(engine.ttftP50Ms ?? -1, 120.0)
        XCTAssertEqual(engine.gpuShare, 90)
        XCTAssertEqual(engine.maxContext, 131_072)
    }

    func testQueueAndTotals() {
        let snap = snapshot()
        XCTAssertEqual(snap.queue.queued, 1)
        XCTAssertEqual(snap.queue.decoding, 2)
        XCTAssertEqual(snap.queue.busyLanes, 3)
        XCTAssertEqual(snap.queue.admissionWaiting, 2)
        XCTAssertEqual(snap.totals.completed, 8)
        XCTAssertEqual(snap.totals.failed, 1)
    }

    func testSessions() {
        let sessions = snapshot().sessions
        XCTAssertEqual(sessions.count, 2)
        // Sorted oldest first.
        XCTAssertEqual(sessions[0].phase, "decode")
        XCTAssertEqual(sessions[0].shortID, "abcd1234")
        XCTAssertTrue(sessions[0].prefillDone)
        let queued = sessions[1]
        XCTAssertEqual(queued.phase, "queued")
        XCTAssertNil(queued.maxNewTokens)
        XCTAssertFalse(queued.prefillDone)
    }

    func testMemory() {
        let memory = snapshot().memory
        XCTAssertEqual(memory.metalCurrent, 31_000_000_000)
        XCTAssertEqual(memory.kvPagesAllocated, 1_000)
        XCTAssertEqual(memory.kvUsedFraction ?? -1, 0.6, accuracy: 1e-9)
        XCTAssertEqual(memory.kvCachedFraction ?? -1, 0.2, accuracy: 1e-9)
        XCTAssertEqual(memory.stateInUse, 2)
        XCTAssertEqual(memory.diskLimit, 64_000_000_000)
        XCTAssertEqual(memory.weightsReleased, false)
        XCTAssertEqual(memory.govCharged, 35_000_000_000)
    }

    func testInstanceAndUptime() {
        let snap = snapshot()
        XCTAssertEqual(snap.instance.model, "TestModel-Q4")
        XCTAssertEqual(snap.instance.pid, 123)
        let uptime = snap.uptimeSeconds(now: 1_750_000_000 + 3_600)
        XCTAssertEqual(uptime ?? -1, 3_600, accuracy: 1e-6)
        // A monotonic-clock started_at must be rejected, not produce nonsense.
        var tweaked = snap
        tweaked.instance.startedAt = 12.5
        XCTAssertNil(tweaked.uptimeSeconds(now: 20))
    }

    func testEmptyPayloadDoesNotRaise() {
        let snap = StatusParser.parse(url: "http://x", label: "x", payload: [:])
        XCTAssertTrue(snap.online)
        XCTAssertFalse(snap.engine.ready)
        XCTAssertNil(snap.engine.decodeTPS)
        XCTAssertTrue(snap.sessions.isEmpty)
        XCTAssertEqual(snap.totals.submitted, 0)
    }

    func testPartialPayload() {
        // Remove whole sections; defaults must fill in.
        var payload = fullPayload()
        for key in ["kv", "state", "disk", "metrics", "scheduler", "memory_governor"] {
            payload.removeValue(forKey: key)
        }
        let again = StatusParser.parse(url: "http://x", label: "x", payload: payload)
        XCTAssertEqual(again.memory.kvPagesAllocated, 0)
        XCTAssertNil(again.memory.kvUsedFraction)
        XCTAssertNil(again.engine.decodeTPS)
        XCTAssertEqual(again.queue.queued, 0)
    }

    func testWrongTypesAreTreatedAsMissing() {
        // Numbers where objects belong, strings where numbers belong: the
        // defensive contract says nil/0, never a crash or garbage.
        let payload: [String: Any] = [
            "ready": "yes-please",  // truthy string coerces like Python bool()
            "metrics": "not-a-dict",
            "kv": ["pages_allocated": "lots"],
            "active_requests": "nope",
            "instance": ["started_at": true],
        ]
        let snap = StatusParser.parse(url: "http://x", label: "x", payload: payload)
        XCTAssertTrue(snap.engine.ready)  // non-empty string is truthy
        XCTAssertNil(snap.engine.decodeTPS)
        XCTAssertEqual(snap.memory.kvPagesAllocated, 0)
        XCTAssertTrue(snap.sessions.isEmpty)
        XCTAssertNil(snap.uptimeSeconds(now: 5))
    }

    func testBooleanIsNotANumber() {
        // Python's isinstance(bool, int) trap: explicit exclusion mirrored here.
        let payload: [String: Any] = [
            "metrics": ["decode_tokens_per_second": true],
            "memory_actual": ["current_bytes": false],
        ]
        let snap = StatusParser.parse(url: "http://x", label: "x", payload: payload)
        XCTAssertNil(snap.engine.decodeTPS)
        XCTAssertNil(snap.memory.metalCurrent)
        XCTAssertEqual(snap.memory.metalHealthy, nil)
    }
}