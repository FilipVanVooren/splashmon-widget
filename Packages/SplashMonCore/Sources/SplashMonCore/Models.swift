import Foundation

/// Phases an active request can be in, in pipeline order (engine Phase enum).
/// Mirrors `splashmon.types.ACTIVE_PHASES`.
public let activePhases: [String] = [
    "queued",
    "waiting_resources",
    "waiting_prefix",
    "prefill",
    "decode",
    "waiting_mask",
]

/// One entry of `active_requests`: a request currently in flight.
public struct SessionInfo: Codable, Sendable, Identifiable, Hashable {
    public var id: String
    public var phase: String
    public var priority: String
    public var promptTokens: Int
    public var promptProcessed: Int
    public var generatedTokens: Int
    public var maxNewTokens: Int?
    public var ageMs: Double
    public var kvMode: String?

    public init(
        id: String,
        phase: String,
        priority: String = "normal",
        promptTokens: Int = 0,
        promptProcessed: Int = 0,
        generatedTokens: Int = 0,
        maxNewTokens: Int? = nil,
        ageMs: Double = 0,
        kvMode: String? = nil
    ) {
        self.id = id
        self.phase = phase
        self.priority = priority
        self.promptTokens = promptTokens
        self.promptProcessed = promptProcessed
        self.generatedTokens = generatedTokens
        self.maxNewTokens = maxNewTokens
        self.ageMs = ageMs
        self.kvMode = kvMode
    }

    public var prefillDone: Bool { promptProcessed >= promptTokens && promptTokens > 0 }

    public var shortID: String {
        if id.isEmpty { return "?" }
        return String(id.prefix(8))
    }
}

/// Engine-reported windowed averages plus the cumulative counters used to
/// derive the live rate client-side.
public struct EngineFacts: Codable, Sendable {
    public var ready: Bool = false
    public var pressure: String = "unknown"
    public var thermal: String = "unknown"
    public var decodeTPS: Double?
    public var prefillTPS: Double?
    public var decodeTokensTotal: Int = 0
    public var prefillTokensTotal: Int = 0
    public var draftAcceptance: Double?
    public var ttftP50Ms: Double?
    public var ttftP95Ms: Double?
    public var itlP50Ms: Double?
    public var itlP95Ms: Double?
    public var cycleMs: Double?
    public var gpuShare: Int?
    public var maxContext: Int?

    public init() {}
}

public struct QueueFacts: Codable, Sendable {
    public var queued: Int = 0
    public var prefilling: Int = 0
    public var decoding: Int = 0
    public var waitingPrefix: Int = 0
    public var waitingResources: Int = 0
    public var waitingMask: Int = 0
    public var admissionWaiting: Int = 0
    public var frontendActive: Int = 0
    public var frontendWaiting: Int = 0

    public init() {}

    public var busyLanes: Int { prefilling + decoding }
}

public struct MemoryFacts: Codable, Sendable {
    public var metalCurrent: Int?
    public var metalPeak: Int?
    public var metalAllocated: Int?
    public var metalHealthy: Bool?
    public var metalFailure: String?

    public var kvBlockTokens: Int = 0
    public var kvPagesAllocated: Int = 0
    public var kvPagesActive: Int = 0
    public var kvPagesCache: Int = 0
    public var kvPagesFree: Int = 0
    public var kvActiveBytes: Int = 0
    public var kvAllocatedBytes: Int = 0
    public var kvReclaimableBytes: Int = 0

    public var stateEntries: Int = 0
    public var stateInUse: Int = 0
    public var stateBytes: Int = 0
    public var stateActiveLanes: Int = 0

    public var diskUsed: Int?
    public var diskLimit: Int?
    public var diskWrittenHour: Int?
    public var diskWrittenDay: Int?

    public var weightsReleased: Bool?
    public var weightsRestoring: Bool?
    public var weightsIdleReleaseSeconds: Double?

    public var govCharged: Int?
    public var govLimit: Int?
    public var govHeadroom: Int?
    public var govSystemPressure: String?

    public init() {}

    public var kvUsedFraction: Double? {
        guard kvPagesAllocated > 0 else { return nil }
        return Double(kvPagesActive) / Double(kvPagesAllocated)
    }

    public var kvCachedFraction: Double? {
        guard kvPagesAllocated > 0 else { return nil }
        return Double(kvPagesCache) / Double(kvPagesAllocated)
    }
}

public struct Totals: Codable, Sendable {
    public var submitted: Int = 0
    public var completed: Int = 0
    public var cancelled: Int = 0
    public var timedOut: Int = 0
    public var failed: Int = 0

    public init() {}
}

public struct CacheFacts: Codable, Sendable {
    public var hitRate: Double?
    public var tokenHitRate: Double?
    public var reusedTokens: Int = 0
    public var promptTokens: Int = 0

    public init() {}
}

public struct InstanceInfo: Codable, Sendable {
    public var model: String?
    public var pid: Int?
    public var host: String?
    public var port: Int?
    /// Epoch seconds, when plausible (monotonic-clock values are rejected).
    public var startedAt: Double?

    public init() {}
}

/// Everything splashmon knows about one server at one instant.
public struct ServerSnapshot: Codable, Sendable, Identifiable {
    /// Stable identity for lists/fleet rows: the normalized server URL.
    public var id: String { url }

    public var url: String
    public var label: String
    public var fetchedAt: Double
    public var online: Bool
    public var error: String?
    public var instance: InstanceInfo
    public var engine: EngineFacts
    public var queue: QueueFacts
    public var memory: MemoryFacts
    public var totals: Totals
    public var cache: CacheFacts
    public var sessions: [SessionInfo]

    public init(
        url: String,
        label: String,
        fetchedAt: Double,
        online: Bool = true,
        error: String? = nil,
        instance: InstanceInfo = InstanceInfo(),
        engine: EngineFacts = EngineFacts(),
        queue: QueueFacts = QueueFacts(),
        memory: MemoryFacts = MemoryFacts(),
        totals: Totals = Totals(),
        cache: CacheFacts = CacheFacts(),
        sessions: [SessionInfo] = []
    ) {
        self.url = url
        self.label = label
        self.fetchedAt = fetchedAt
        self.online = online
        self.error = error
        self.instance = instance
        self.engine = engine
        self.queue = queue
        self.memory = memory
        self.totals = totals
        self.cache = cache
        self.sessions = sessions
    }

    public var model: String? { instance.model }

    /// Server uptime from `instance.started_at` when it looks like an epoch
    /// timestamp; nil otherwise (the store falls back to first-seen).
    public func uptimeSeconds(now: Double = Date().timeIntervalSince1970) -> Double? {
        guard let started = instance.startedAt else { return nil }
        // Reject monotonic-clock values and millisecond epochs heuristically.
        guard started > 1_000_000_000, started < 100_000_000_000 else { return nil }
        return max(0, now - started)
    }
}