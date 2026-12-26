import Foundation

/// Live rates derived client-side by differencing cumulative token counters
/// between polls. Port of `splashmon.history.LiveRates`.
public struct LiveRates: Sendable {
    public var decodeTPS: Double?
    public var prefillTPS: Double?

    public init(decodeTPS: Double? = nil, prefillTPS: Double? = nil) {
        self.decodeTPS = decodeTPS
        self.prefillTPS = prefillTPS
    }
}

/// Per-server sample history: sparkline buffers and live-rate derivation.
/// Port of `splashmon.history.ServerHistory`.
public final class ServerHistory {
    /// Samples kept per server (~4 minutes at the default 2 s poll).
    public static let capacity = 120

    public let url: String
    public private(set) var label: String
    public private(set) var decodeSpark: [Double] = []
    public private(set) var prefillSpark: [Double] = []
    public private(set) var lastSnapshot: ServerSnapshot?
    public private(set) var firstSeen: Double = 0

    // Baseline for client-side rate derivation.
    private var prevDecodeTotal: Int?
    private var prevPrefillTotal: Int = 0
    private var prevTimestamp: Double?
    private var prevOnline: Bool = false

    public init(url: String, label: String = "") {
        self.url = url
        self.label = label
    }

    /// Record one snapshot; return the live rates derived from it.
    @discardableResult
    public func observe(_ snapshot: ServerSnapshot) -> LiveRates {
        var rates = LiveRates()
        if firstSeen == 0 {
            firstSeen = snapshot.fetchedAt
        }

        if snapshot.online {
            var deltaSeconds: Double?
            if let previous = prevTimestamp, prevOnline {
                deltaSeconds = snapshot.fetchedAt - previous
            }
            let totalsReset = prevDecodeTotal != nil
                && snapshot.engine.decodeTokensTotal < (prevDecodeTotal ?? 0)
            if let deltaSeconds, deltaSeconds > 0, !totalsReset,
               let previousDecode = prevDecodeTotal
            {
                let decodedDelta = snapshot.engine.decodeTokensTotal - previousDecode
                let prefilledDelta = snapshot.engine.prefillTokensTotal - prevPrefillTotal
                if decodedDelta >= 0 {
                    rates.decodeTPS = Double(decodedDelta) / deltaSeconds
                }
                if prefilledDelta >= 0 {
                    rates.prefillTPS = Double(prefilledDelta) / deltaSeconds
                }
            }
            // Prefer the delta; fall back to the engine's own average.
            let shownDecode = rates.decodeTPS ?? snapshot.engine.decodeTPS
            let shownPrefill = rates.prefillTPS ?? snapshot.engine.prefillTPS
            appendSample(&decodeSpark, shownDecode ?? 0)
            appendSample(&prefillSpark, shownPrefill ?? 0)
            prevDecodeTotal = snapshot.engine.decodeTokensTotal
            prevPrefillTotal = snapshot.engine.prefillTokensTotal
            prevTimestamp = snapshot.fetchedAt
        }

        prevOnline = snapshot.online
        lastSnapshot = snapshot
        label = snapshot.label
        return rates
    }

    private func appendSample(_ samples: inout [Double], _ value: Double) {
        samples.append(value)
        if samples.count > Self.capacity {
            samples.removeFirst(samples.count - Self.capacity)
        }
    }

    public var latestDecodeTPS: Double? {
        if let last = decodeSpark.last { return last }
        if let snapshot = lastSnapshot, snapshot.online { return snapshot.engine.decodeTPS }
        return nil
    }

    public var latestPrefillTPS: Double? {
        if let last = prefillSpark.last { return last }
        if let snapshot = lastSnapshot, snapshot.online { return snapshot.engine.prefillTPS }
        return nil
    }

    /// Reported `started_at` wins; otherwise fall back to first-seen.
    public func uptimeSeconds(now: Double) -> Double? {
        guard let snapshot = lastSnapshot else { return nil }
        if let reported = snapshot.uptimeSeconds(now: now) { return reported }
        guard firstSeen > 0 else { return nil }
        return max(0, now - firstSeen)
    }
}

/// All servers' histories, keyed by URL. Port of `splashmon.history.HistoryStore`.
public final class HistoryStore {
    private var histories: [String: ServerHistory] = [:]

    public init() {}

    public func history(_ url: String, label: String = "") -> ServerHistory {
        if let existing = histories[url] { return existing }
        let created = ServerHistory(url: url, label: label)
        histories[url] = created
        return created
    }

    @discardableResult
    public func observeAll(_ snapshots: [ServerSnapshot]) -> [String: LiveRates] {
        var output: [String: LiveRates] = [:]
        for snapshot in snapshots {
            output[snapshot.url] = history(snapshot.url, label: snapshot.label)
                .observe(snapshot)
        }
        return output
    }

    public var urls: [String] { Array(histories.keys) }

    public func allHistories() -> [String: ServerHistory] { histories }
}