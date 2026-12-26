import XCTest

@testable import SplashMonCore

/// Port of upstream tests/test_history.py.
final class HistoryTests: XCTestCase {
    private func snap(_ payload: [String: Any], url: String = "http://x:8000", at: Double)
        -> ServerSnapshot
    {
        var snapshot = StatusParser.parse(url: url, label: "x", payload: payload)
        snapshot.fetchedAt = at
        return snapshot
    }

    func testLiveRatesFromCounters() {
        let store = HistoryStore()
        store.observeAll([snap(fullPayload(), at: 100)])

        var bumped = fullPayload()
        var metrics = bumped["metrics"] as! [String: Any]
        metrics["decode_output_tokens"] = 1_800
        metrics["prefill_input_tokens"] = 9_000
        bumped["metrics"] = metrics
        let rates = store.observeAll([snap(bumped, at: 102)])["http://x:8000"]
        XCTAssertEqual(rates?.decodeTPS ?? -1, 400.0)
        XCTAssertEqual(rates?.prefillTPS ?? -1, 2_000.0)
    }

    func testFirstSampleHasNoDeltaRate() {
        let store = HistoryStore()
        let rates = store.observeAll([snap(fullPayload(), at: 1)])[
            "http://x:8000"]
        XCTAssertNil(rates?.decodeTPS)  // no baseline yet
        let history = store.history("http://x:8000")
        // …but the sparkline still records the engine's own average.
        XCTAssertEqual(history.decodeSpark, [380.0])
    }

    func testServerRestartResetsBaseline() {
        let store = HistoryStore()
        store.observeAll([snap(fullPayload(), at: 100)])
        // Totals go backwards => engine restarted; no bogus negative rate.
        var restarted = fullPayload()
        var metrics = restarted["metrics"] as! [String: Any]
        metrics["decode_output_tokens"] = 5
        restarted["metrics"] = metrics
        let rates = store.observeAll([snap(restarted, at: 102)])["http://x:8000"]
        XCTAssertNil(rates?.decodeTPS)
        // And the next delta works against the new baseline.
        var later = restarted
        metrics = later["metrics"] as! [String: Any]
        metrics["decode_output_tokens"] = 105
        later["metrics"] = metrics
        let nextRates = store.observeAll([snap(later, at: 104)])["http://x:8000"]
        XCTAssertEqual(nextRates?.decodeTPS ?? -1, 50.0)
    }

    func testOfflineSnapshotsDoNotPolluteRates() {
        let store = HistoryStore()
        store.observeAll([snap(fullPayload(), at: 100)])
        var offline = snap(fullPayload(), at: 102)
        offline.online = false
        offline.error = "connection refused"
        store.observeAll([offline])

        func bumped(extra: Int, at: Double) -> ServerSnapshot {
            var payload = fullPayload()
            var metrics = payload["metrics"] as! [String: Any]
            metrics["decode_output_tokens"] = 1_000 + extra
            payload["metrics"] = metrics
            return snap(payload, at: at)
        }

        // Recovery tick re-baselines without computing a rate across the outage.
        let recoveryRates = store.observeAll([bumped(extra: 200, at: 104)])["http://x:8000"]
        XCTAssertNil(recoveryRates?.decodeTPS)
        // The tick after that measures against the fresh baseline.
        let nextRates = store.observeAll([bumped(extra: 400, at: 106)])["http://x:8000"]
        XCTAssertEqual(nextRates?.decodeTPS ?? -1, 100.0)
        XCTAssertTrue(store.history("http://x:8000").lastSnapshot?.online == true)
    }

    func testUptimePrefersReportedStartedAt() {
        let store = HistoryStore()
        var payload = fullPayload()
        var instance = payload["instance"] as! [String: Any]
        instance["started_at"] = 1_750_000_000.0
        payload["instance"] = instance
        let observed = snap(payload, at: 1_750_000_000.0)
        store.observeAll([observed])
        let history = store.history("http://x:8000")
        XCTAssertEqual(
            history.uptimeSeconds(now: 1_750_001_500.0) ?? -1, 1_500.0, accuracy: 1e-6)

        // A monotonic-clock value is rejected; uptime falls back to first-seen.
        let other = HistoryStore()
        instance["started_at"] = 3.0
        payload["instance"] = instance
        let snap2 = snap(payload, at: 500)
        other.observeAll([snap2])
        let history2 = other.history("http://x:8000")
        let uptime = history2.uptimeSeconds(now: 510.0)
        XCTAssertNotNil(uptime)
        XCTAssertEqual(uptime ?? -1, 10.0, accuracy: 1.0)
    }

    func testSparkBuffersAreCapped() {
        let history = ServerHistory(url: "http://x")
        var snapshot = StatusParser.parse(url: "http://x", label: "x", payload: [:])
        for index in 0..<(ServerHistory.capacity + 30) {
            snapshot.fetchedAt = Double(index)
            history.observe(snapshot)
        }
        XCTAssertEqual(history.decodeSpark.count, ServerHistory.capacity)
        XCTAssertEqual(history.prefillSpark.count, ServerHistory.capacity)
    }
}