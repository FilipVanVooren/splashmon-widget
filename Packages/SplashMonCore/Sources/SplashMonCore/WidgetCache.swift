import Foundation

/// The app→widget hand-off format: display-ready primitives written into the
/// App Group container after every poll batch, read by widget timeline
/// providers (which never re-derive anything themselves).
public struct SessionCacheEntry: Codable, Sendable, Equatable {
    public var id: String
    public var phase: String
    public var priority: String
    public var promptTokens: Int
    public var promptProcessed: Int
    public var generatedTokens: Int
    public var maxNewTokens: Int?
    public var ageMs: Double

    public init(_ session: SessionInfo) {
        id = session.id
        phase = session.phase
        priority = session.priority
        promptTokens = session.promptTokens
        promptProcessed = session.promptProcessed
        generatedTokens = session.generatedTokens
        maxNewTokens = session.maxNewTokens
        ageMs = session.ageMs
    }
}

public struct ServerCache: Codable, Sendable, Equatable, Identifiable {
    public var url: String
    /// Stable identity for widget lists: the normalized server URL.
    public var id: String { url }
    public var label: String
    public var online: Bool
    public var error: String?
    public var model: String?
    public var ready: Bool
    public var pressure: String
    public var thermal: String

    // Throughput (live = client-derived delta preferred, avg = engine window).
    public var decodeTPSLive: Double?
    public var decodeTPSAvg: Double?
    public var prefillTPSLive: Double?
    public var prefillTPSAvg: Double?
    public var decodeSpark: [Double]
    public var prefillSpark: [Double]

    // Latency & speculation.
    public var ttftP50Ms: Double?
    public var ttftP95Ms: Double?
    public var itlP50Ms: Double?
    public var itlP95Ms: Double?
    public var cycleMs: Double?
    public var draftAcceptance: Double?
    public var gpuShare: Int?
    public var maxContext: Int?
    public var uptimeSeconds: Double?

    // Queue.
    public var queued: Int
    public var prefilling: Int
    public var decoding: Int
    public var busyLanes: Int
    public var frontendActive: Int

    // Memory.
    public var kvPagesAllocated: Int
    public var kvPagesActive: Int
    public var kvPagesCache: Int
    public var kvUsedFraction: Double?
    public var kvCachedFraction: Double?
    public var metalCurrent: Int?
    public var metalPeak: Int?
    public var govCharged: Int?
    public var govLimit: Int?
    public var diskUsed: Int?
    public var diskLimit: Int?

    // Counters.
    public var submitted: Int
    public var completed: Int
    public var failed: Int
    public var hitRate: Double?

    /// Oldest-first, capped for widget real estate.
    public var sessions: [SessionCacheEntry]

    public init(url: String, label: String) {
        self.url = url
        self.label = label
        online = true
        error = nil
        model = nil
        ready = false
        pressure = "unknown"
        thermal = "unknown"
        decodeTPSLive = nil
        decodeTPSAvg = nil
        prefillTPSLive = nil
        prefillTPSAvg = nil
        decodeSpark = []
        prefillSpark = []
        ttftP50Ms = nil
        ttftP95Ms = nil
        itlP50Ms = nil
        itlP95Ms = nil
        cycleMs = nil
        draftAcceptance = nil
        gpuShare = nil
        maxContext = nil
        uptimeSeconds = nil
        queued = 0
        prefilling = 0
        decoding = 0
        busyLanes = 0
        frontendActive = 0
        kvPagesAllocated = 0
        kvPagesActive = 0
        kvPagesCache = 0
        kvUsedFraction = nil
        kvCachedFraction = nil
        metalCurrent = nil
        metalPeak = nil
        govCharged = nil
        govLimit = nil
        diskUsed = nil
        diskLimit = nil
        submitted = 0
        completed = 0
        failed = 0
        hitRate = nil
        sessions = []
    }

    /// How many sparkline samples widgets carry (app keeps 120).
    public static let sparkCap = 60
    /// How many sessions widgets carry (oldest first).
    public static let sessionCap = 12
}

public struct FleetAggregate: Codable, Sendable, Equatable {
    public var onlineCount: Int
    public var totalCount: Int
    /// Sum of per-server displayed decode TPS across online servers, like the
    /// TUI status bar's Σ figure.
    public var totalDecodeTPS: Double?

    public init(onlineCount: Int = 0, totalCount: Int = 0, totalDecodeTPS: Double? = nil) {
        self.onlineCount = onlineCount
        self.totalCount = totalCount
        self.totalDecodeTPS = totalDecodeTPS
    }
}

public struct FleetCache: Codable, Sendable, Equatable {
    public static let currentVersion = 1

    public var version: Int
    public var updatedAt: Double
    public var servers: [ServerCache]
    public var aggregate: FleetAggregate

    public init(
        version: Int = FleetCache.currentVersion,
        updatedAt: Double,
        servers: [ServerCache],
        aggregate: FleetAggregate
    ) {
        self.version = version
        self.updatedAt = updatedAt
        self.servers = servers
        self.aggregate = aggregate
    }

    /// Build the widget payload from a poll round. Histories supply sparklines
    /// and live rates; without them (e.g. a widget's own direct fetch) the
    /// engine-reported averages are used and sparks stay single-point.
    public static func make(
        snapshots: [ServerSnapshot],
        histories: [String: ServerHistory] = [:],
        now: Double = Date().timeIntervalSince1970
    ) -> FleetCache {
        var caches: [ServerCache] = []
        var totalDecode = 0.0
        var onlineCount = 0
        for snapshot in snapshots {
            var entry = ServerCache(url: snapshot.url, label: snapshot.label)
            entry.online = snapshot.online
            entry.error = snapshot.error
            entry.model = snapshot.model
            entry.ready = snapshot.engine.ready
            entry.pressure = snapshot.engine.pressure
            entry.thermal = snapshot.engine.thermal

            let history = histories[snapshot.url]
            if snapshot.online {
                onlineCount += 1
            }
            entry.decodeTPSLive = history?.latestDecodeTPS ?? snapshot.engine.decodeTPS
            entry.decodeTPSAvg = snapshot.engine.decodeTPS
            entry.prefillTPSLive = history?.latestPrefillTPS ?? snapshot.engine.prefillTPS
            entry.prefillTPSAvg = snapshot.engine.prefillTPS
            if let history {
                entry.decodeSpark = Array(history.decodeSpark.suffix(ServerCache.sparkCap))
                entry.prefillSpark = Array(history.prefillSpark.suffix(ServerCache.sparkCap))
                entry.uptimeSeconds = history.uptimeSeconds(now: now)
            } else {
                entry.decodeSpark = entry.decodeTPSLive.map { [$0] } ?? []
                entry.prefillSpark = entry.prefillTPSLive.map { [$0] } ?? []
                entry.uptimeSeconds = snapshot.uptimeSeconds(now: now)
            }
            if snapshot.online, let decode = entry.decodeTPSLive ?? snapshot.engine.decodeTPS {
                totalDecode += decode
            }

            entry.ttftP50Ms = snapshot.engine.ttftP50Ms
            entry.ttftP95Ms = snapshot.engine.ttftP95Ms
            entry.itlP50Ms = snapshot.engine.itlP50Ms
            entry.itlP95Ms = snapshot.engine.itlP95Ms
            entry.cycleMs = snapshot.engine.cycleMs
            entry.draftAcceptance = snapshot.engine.draftAcceptance
            entry.gpuShare = snapshot.engine.gpuShare
            entry.maxContext = snapshot.engine.maxContext

            entry.queued = snapshot.queue.queued
            entry.prefilling = snapshot.queue.prefilling
            entry.decoding = snapshot.queue.decoding
            entry.busyLanes = snapshot.queue.busyLanes
            entry.frontendActive = snapshot.queue.frontendActive

            entry.kvPagesAllocated = snapshot.memory.kvPagesAllocated
            entry.kvPagesActive = snapshot.memory.kvPagesActive
            entry.kvPagesCache = snapshot.memory.kvPagesCache
            entry.kvUsedFraction = snapshot.memory.kvUsedFraction
            entry.kvCachedFraction = snapshot.memory.kvCachedFraction
            entry.metalCurrent = snapshot.memory.metalCurrent
            entry.metalPeak = snapshot.memory.metalPeak
            entry.govCharged = snapshot.memory.govCharged
            entry.govLimit = snapshot.memory.govLimit
            entry.diskUsed = snapshot.memory.diskUsed
            entry.diskLimit = snapshot.memory.diskLimit

            entry.submitted = snapshot.totals.submitted
            entry.completed = snapshot.totals.completed
            entry.failed = snapshot.totals.failed
            entry.hitRate = snapshot.cache.hitRate

            entry.sessions = snapshot.sessions
                .prefix(ServerCache.sessionCap)
                .map(SessionCacheEntry.init)

            caches.append(entry)
        }
        let aggregate = FleetAggregate(
            onlineCount: onlineCount,
            totalCount: snapshots.count,
            totalDecodeTPS: snapshots.isEmpty ? nil : totalDecode
        )
        return FleetCache(updatedAt: now, servers: caches, aggregate: aggregate)
    }
}

/// Atomic JSON hand-off file in the App Group container. Falls back to a
/// temp directory when no App Group is available (unit tests, unsigned dev
/// runs), so the code path stays exercisable everywhere.
public struct WidgetCacheStore {
    public static let fileName = "splashmon-fleet-cache.json"

    public let directory: URL

    public init(directory: URL? = nil) {
        if let directory {
            self.directory = directory
        } else if let container = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: SplashMonConstants.appGroupID)
        {
            self.directory = container.appendingPathComponent("SplashMon", isDirectory: true)
        } else {
            self.directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("SplashMonCoreCache", isDirectory: true)
        }
        try? FileManager.default.createDirectory(
            at: self.directory, withIntermediateDirectories: true)
    }

    public var fileURL: URL { directory.appendingPathComponent(Self.fileName) }

    public func write(_ cache: FleetCache) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(cache)
        try data.write(to: fileURL, options: .atomic)
    }

    public func read() -> FleetCache? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return try? JSONDecoder().decode(FleetCache.self, from: data)
    }

    public func age(of cache: FleetCache, now: Double) -> Double {
        max(0, now - cache.updatedAt)
    }

    /// Widgets render cached data while it is younger than `maxAge`; beyond
    /// that they fall back to their own direct fetch.
    public func isFresh(_ cache: FleetCache, now: Double, maxAge: Double = 120) -> Bool {
        age(of: cache, now: now) <= maxAge
    }

    public func clear() throws {
        try FileManager.default.removeItem(at: fileURL)
    }
}