import Foundation

/// Defensive walkers over a decoded `/status` body, mirroring
/// `splashmon.types._dig/_num/_int/_bool/_opt_int/_str`: every lookup yields
/// nil/0 rather than raising, so an older or newer engine never crashes the
/// monitor.
enum JSONDig {
    static func value(in payload: [String: Any], _ path: [String]) -> Any? {
        var node: Any = payload
        for key in path {
            guard let dict = node as? [String: Any], let next = dict[key] else { return nil }
            node = next
        }
        return node
    }

    /// JSON `true`/`false` arrive as __NSCFBoolean, whose `objCType` is "c".
    /// Plain numbers must not be mistaken for booleans (and vice versa).
    static func isBoolean(_ value: Any) -> Bool {
        guard let number = value as? NSNumber else { return false }
        return String(cString: number.objCType) == "c"
    }

    static func number(_ payload: [String: Any], _ path: [String]) -> Double? {
        guard let value = value(in: payload, path) else { return nil }
        if isBoolean(value) { return nil }
        guard let number = value as? NSNumber else { return nil }
        return number.doubleValue
    }

    static func integer(_ payload: [String: Any], _ path: [String]) -> Int {
        guard let value = number(payload, path) else { return 0 }
        return truncated(value)
    }

    static func optionalInteger(_ payload: [String: Any], _ path: [String]) -> Int? {
        guard let value = number(payload, path) else { return nil }
        return truncated(value)
    }

    static func boolean(_ payload: [String: Any], _ path: [String]) -> Bool? {
        guard let value = value(in: payload, path) else { return nil }
        guard isBoolean(value) else { return nil }
        return (value as? NSNumber)?.boolValue
    }

    static func string(_ payload: [String: Any], _ path: [String]) -> String? {
        guard let value = value(in: payload, path) else { return nil }
        guard let text = value as? String, !text.isEmpty else { return nil }
        return text
    }

    /// Python's `int(float)` truncates toward zero; NaN/inf become 0/nil-ish.
    static func truncated(_ value: Double) -> Int {
        guard value.isFinite else { return 0 }
        return Int(value)
    }

    /// Truthiness for the handful of fields upstream coerces with `bool(...)`.
    static func truthy(_ payload: [String: Any], _ path: [String]) -> Bool {
        guard let value = value(in: payload, path) else { return false }
        if isBoolean(value) { return (value as? NSNumber)?.boolValue ?? false }
        if let number = value as? NSNumber { return number.doubleValue != 0 }
        if let text = value as? String { return !text.isEmpty }
        return false
    }
}

/// Parses a Splash server's `/status` JSON into typed, display-ready
/// snapshots. Port of `splashmon/types.py::parse_status`.
public enum StatusParser {
    /// Build a ServerSnapshot from a decoded `/status` body.
    public static func parse(
        url: String,
        label: String,
        payload: [String: Any],
        now: Double = Date().timeIntervalSince1970
    ) -> ServerSnapshot {
        func sub(_ key: String) -> [String: Any] {
            payload[key] as? [String: Any] ?? [:]
        }
        let metrics = sub("metrics")
        let kv = sub("kv")
        let state = sub("state")
        let disk = sub("disk")
        let scheduler = sub("scheduler")
        let governor = sub("memory_governor")
        let weights = sub("weights")
        let admission = sub("admission")
        let frontend = sub("frontend")
        let cache = sub("cache")

        var instance = InstanceInfo()
        instance.model = JSONDig.string(payload, ["instance", "model"])
        instance.pid = JSONDig.optionalInteger(payload, ["instance", "pid"])
        instance.host = JSONDig.string(payload, ["instance", "host"])
        instance.port = JSONDig.optionalInteger(payload, ["instance", "port"])
        instance.startedAt = JSONDig.number(payload, ["instance", "started_at"])

        var engine = EngineFacts()
        engine.ready = JSONDig.truthy(payload, ["ready"])
        engine.pressure = JSONDig.string(payload, ["memory_pressure"]) ?? "unknown"
        engine.thermal = JSONDig.string(payload, ["thermal_state"]) ?? "unknown"
        engine.decodeTPS = JSONDig.number(metrics, ["decode_tokens_per_second"])
        engine.prefillTPS = JSONDig.number(metrics, ["prefill_tokens_per_second"])
        engine.decodeTokensTotal = JSONDig.integer(metrics, ["decode_output_tokens"])
        engine.prefillTokensTotal = JSONDig.integer(metrics, ["prefill_input_tokens"])
        engine.draftAcceptance = JSONDig.number(metrics, ["draft_acceptance_rate"])
        engine.ttftP50Ms = JSONDig.number(metrics, ["ttft_ms", "p50"])
        engine.ttftP95Ms = JSONDig.number(metrics, ["ttft_ms", "p95"])
        engine.itlP50Ms = JSONDig.number(metrics, ["itl_ms", "p50"])
        engine.itlP95Ms = JSONDig.number(metrics, ["itl_ms", "p95"])
        engine.cycleMs = JSONDig.number(metrics, ["decode_cycle_ms"])
        engine.gpuShare = JSONDig.optionalInteger(payload, ["gpu_share", "percent"])
        engine.maxContext = JSONDig.optionalInteger(payload, ["maximum_context_tokens"])

        var queue = QueueFacts()
        queue.queued = JSONDig.integer(scheduler, ["queued"])
        queue.prefilling = JSONDig.integer(scheduler, ["prefilling"])
        queue.decoding = JSONDig.integer(scheduler, ["decoding"])
        queue.waitingPrefix = JSONDig.integer(scheduler, ["waiting_prefix"])
        queue.waitingResources = JSONDig.integer(scheduler, ["waiting_resources"])
        queue.waitingMask = JSONDig.integer(scheduler, ["waiting_mask"])
        queue.admissionWaiting = JSONDig.integer(admission, ["waiting"])
        queue.frontendActive = JSONDig.integer(frontend, ["active"])
        queue.frontendWaiting = JSONDig.integer(frontend, ["waiting"])

        var memory = MemoryFacts()
        memory.metalCurrent = JSONDig.optionalInteger(payload, ["memory_actual", "current_bytes"])
        memory.metalPeak = JSONDig.optionalInteger(payload, ["memory_actual", "peak_bytes"])
        memory.metalAllocated = JSONDig.optionalInteger(payload, ["memory_actual", "allocated_bytes"])
        memory.metalHealthy = JSONDig.boolean(payload, ["metal", "healthy"])
        memory.metalFailure = JSONDig.string(payload, ["metal", "failure_reason"])
        memory.kvBlockTokens = JSONDig.integer(kv, ["block_tokens"])
        memory.kvPagesAllocated = JSONDig.integer(kv, ["pages_allocated"])
        memory.kvPagesActive = JSONDig.integer(kv, ["pages_active"])
        memory.kvPagesCache = JSONDig.integer(kv, ["pages_cache"])
        memory.kvPagesFree = JSONDig.integer(kv, ["pages_free"])
        memory.kvActiveBytes = JSONDig.integer(kv, ["active_bytes"])
        memory.kvAllocatedBytes = JSONDig.integer(kv, ["allocated_bytes"])
        memory.kvReclaimableBytes = JSONDig.integer(kv, ["reclaimable_bytes"])
        memory.stateEntries = JSONDig.integer(state, ["entries"])
        memory.stateInUse = JSONDig.integer(state, ["in_use"])
        memory.stateBytes = JSONDig.integer(state, ["bytes"])
        memory.stateActiveLanes = JSONDig.integer(state, ["active_lanes"])
        memory.diskUsed = JSONDig.optionalInteger(disk, ["used_bytes"])
        memory.diskLimit = JSONDig.optionalInteger(disk, ["limit_bytes"])
        memory.diskWrittenHour = JSONDig.optionalInteger(disk, ["written_last_hour_bytes"])
        memory.diskWrittenDay = JSONDig.optionalInteger(disk, ["written_last_day_bytes"])
        memory.weightsReleased = JSONDig.boolean(weights, ["released"])
        memory.weightsRestoring = JSONDig.boolean(weights, ["restoring"])
        memory.weightsIdleReleaseSeconds = JSONDig.number(weights, ["idle_release_seconds"])
        memory.govCharged = JSONDig.optionalInteger(governor, ["charged_bytes"])
        memory.govLimit = JSONDig.optionalInteger(governor, ["limit_bytes"])
        memory.govHeadroom = JSONDig.optionalInteger(governor, ["headroom_bytes"])
        memory.govSystemPressure = JSONDig.string(governor, ["system_pressure"])

        var totals = Totals()
        totals.submitted = JSONDig.integer(payload, ["requests", "submitted"])
        totals.completed = JSONDig.integer(payload, ["requests", "completed"])
        totals.cancelled = JSONDig.integer(payload, ["requests", "cancelled"])
        totals.timedOut = JSONDig.integer(payload, ["requests", "timed_out"])
        totals.failed = JSONDig.integer(payload, ["requests", "failed"])

        var cacheFacts = CacheFacts()
        cacheFacts.hitRate = JSONDig.number(cache, ["hit_rate"])
        cacheFacts.tokenHitRate = JSONDig.number(cache, ["token_hit_rate"])
        cacheFacts.reusedTokens = JSONDig.integer(cache, ["reused_tokens"])
        cacheFacts.promptTokens = JSONDig.integer(cache, ["prompt_tokens"])

        return ServerSnapshot(
            url: url,
            label: label,
            fetchedAt: now,
            online: true,
            error: nil,
            instance: instance,
            engine: engine,
            queue: queue,
            memory: memory,
            totals: totals,
            cache: cacheFacts,
            sessions: parseSessions(payload)
        )
    }

    /// Parse `active_requests` into sessions, oldest first (the longest-running
    /// session stays on top of the table).
    public static func parseSessions(_ payload: [String: Any]) -> [SessionInfo] {
        var sessions: [SessionInfo] = []
        guard let items = payload["active_requests"] as? [[String: Any]] else { return sessions }
        for item in items {
            var session = SessionInfo(
                id: (item["id"] as? String) ?? "",
                phase: (item["phase"] as? String) ?? "unknown",
                priority: (item["priority"] as? String) ?? "normal"
            )
            session.promptTokens = JSONDig.integer(item, ["prompt_tokens"])
            session.promptProcessed = JSONDig.integer(item, ["prompt_processed"])
            session.generatedTokens = JSONDig.integer(item, ["generated_tokens"])
            session.maxNewTokens = JSONDig.optionalInteger(item, ["max_new_tokens"])
            session.ageMs = JSONDig.number(item, ["age_ms"]) ?? 0
            session.kvMode = JSONDig.string(item, ["kv_mode"])
            sessions.append(session)
        }
        sessions.sort { $0.ageMs > $1.ageMs }
        return sessions
    }
}