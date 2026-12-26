import Foundation

/// A fake Splash feed for development, demos and tests — port of
/// `splashmon/demo.py`. Simulated servers emit raw `/status`-shaped payloads
/// that go through the very same parser as live data, so the demo exercises
/// the real code path end to end.
///
/// Types are internal (not public): they exist for the demo feature and the
/// test-suite; consumers interact through `DemoSource`.
final class DemoSession {
    let id: String
    var phase: String
    var priority: String
    var promptTokens: Int
    var promptProcessed: Int
    var generatedTokens: Int
    var maxNewTokens: Int
    let born: Double
    var laneSpeed: Double

    init(now: Double, rng: inout SeededRandom) {
        let high = rng.next()
        let low = rng.next()
        id = String(format: "%08llx%08llx%08llx%08llx",
                    high >> 32, high & 0xFFFF_FFFF, low >> 32, low & 0xFFFF_FFFF)
        // 32 hex chars would be nicer; keep it simple and unique enough.
        phase = "queued"
        priority = rng.weightedPick(
            [(item: "foreground", weight: 2.0), (item: "normal", weight: 6.0),
             (item: "background", weight: 2.0)])
        promptTokens = rng.pick([768, 1_536, 3_072, 8_192, 16_384, 32_768])
        promptProcessed = 0
        generatedTokens = 0
        maxNewTokens = rng.pick([256, 512, 1_024, 2_048, 4_096])
        born = now
        laneSpeed = rng.uniform(0.7, 1.3)
    }

    func json(now: Double) -> [String: Any] {
        [
            "id": id,
            "phase": phase,
            "priority": priority,
            "prompt_tokens": promptTokens,
            "prompt_processed": promptProcessed,
            "generated_tokens": generatedTokens,
            "max_new_tokens": maxNewTokens,
            "age_ms": (now - born) * 1000.0,
            "kv_mode": "resident",
        ]
    }
}

final class DemoServer {
    static let models: [(name: String, decodeCapacity: Double, prefillCapacity: Double)] = [
        ("Qwen4-35B-A3B-UD-Q4_K_XL", 396.0, 7_400.0),
        ("Gemma3-27B-it-Q4_K_M", 148.0, 5_200.0),
        ("Splendor-30B-A3B-Q4", 285.0, 6_800.0),
    ]

    let index: Int
    var rng: SeededRandom
    let model: String
    let decodeCapacity: Double
    let prefillCapacity: Double
    let url: String
    let label: String
    let pid: Int
    let startedAt: Double
    var sessions: [DemoSession] = []
    var completed: Int
    var submitted: Int
    var cancelled: Int
    var timedOut = 0
    var failed: Int
    var decodeTokensTotal: Int
    var prefillTokensTotal: Int
    let kvPagesAllocated: Int
    let kvCacheFraction: Double
    let metalBase: Double
    var metalPeak: Double
    var diskUsed: Double
    let diskLimit = 64e9
    var lastPollUptime: Double
    let wavePhase: Double

    // Simulation state carried between polls.
    var kvActivePages = 0
    var kvCachePages = 0
    var metalCurrent = 0.0
    var liveDecodeTPS = 0.0
    var livePrefillTPS = 0.0

    init(index: Int, seed: UInt64) {
        self.index = index
        rng = SeededRandom(seed: seed &* 1000 &+ UInt64(index))
        let chosen = Self.models[index % Self.models.count]
        model = chosen.name
        decodeCapacity = chosen.decodeCapacity
        prefillCapacity = chosen.prefillCapacity
        let family = model.split(separator: "-").first.map(String.init)?.lowercased() ?? "demo"
        url = "demo://\(family)-\(index)"
        label = "demo-" + String(UnicodeScalar(UInt32(97 + index)) ?? UnicodeScalar(97))
        pid = 40_000 + index * 137
        let now = Date().timeIntervalSince1970
        startedAt = now - rng.uniform(20 * 60, 5 * 3600)
        completed = rng.randint(20, 399)
        submitted = completed + rng.randint(0, 6)
        cancelled = rng.randint(0, 3)
        failed = rng.pick([0, 0, 0, 1])
        decodeTokensTotal = Int(Double(completed) * rng.uniform(400, 1_400))
        prefillTokensTotal = Int(Double(decodeTokensTotal) * rng.uniform(2, 6))
        kvPagesAllocated = rng.pick([10_240, 20_480, 40_960])
        kvCacheFraction = rng.uniform(0.15, 0.35)
        metalBase = rng.uniform(18e9, 26e9)
        metalPeak = metalBase
        diskUsed = rng.uniform(2e9, 30e9)
        lastPollUptime = ProcessInfo.processInfo.systemUptime
        wavePhase = rng.uniform(0, 2 * Double.pi)

        // Seed a little activity so the first paint is not empty.
        for _ in 0..<rng.randint(1, 3) {
            var session = DemoSession(now: now, rng: &rng)
            session.phase = rng.pick(["prefill", "decode", "decode"])
            if session.phase == "prefill" {
                session.promptProcessed = Int(Double(session.promptTokens) * rng.uniform(0.1, 0.8))
            } else {
                session.promptProcessed = session.promptTokens
                session.generatedTokens =
                    Int(rng.uniform(16, Double(session.maxNewTokens) * 0.6))
            }
            sessions.append(session)
        }
    }

    // -- simulation ---------------------------------------------------------

    private func spawn(now: Double) {
        if sessions.count < 8, rng.chance(0.45) {
            sessions.append(DemoSession(now: now, rng: &rng))
            submitted += 1
        }
    }

    /// Advance the simulation by dt seconds of wall-clock serving.
    func step(dt: Double, now: Double) {
        spawn(now: now)

        var prefilling = sessions.filter { $0.phase == "prefill" }
        var decoding = sessions.filter { $0.phase == "decode" }
        var queued = sessions.filter { $0.phase == "queued" }

        var prefilledNow = 0
        if !prefilling.isEmpty {
            let per = prefillCapacity * rng.uniform(0.9, 1.1) / Double(prefilling.count)
            for session in prefilling {
                let rawTarget = min(
                    Double(session.promptTokens),
                    Double(session.promptProcessed) + per * dt * session.laneSpeed)
                let target = Int(rawTarget)
                prefilledNow += target - session.promptProcessed
                session.promptProcessed = target
                if session.promptProcessed >= session.promptTokens {
                    session.phase = "decode"
                }
            }
        }

        var produced = 0
        if !decoding.isEmpty {
            let lanes = min(decoding.count, 4)
            let per = decodeCapacity * rng.uniform(0.92, 1.08) / Double(lanes)
            for session in decoding {
                let gain = per * dt * session.laneSpeed
                var whole = Int(gain)
                if rng.chance(gain - Double(whole)) {
                    whole += 1
                }
                session.generatedTokens += whole
                produced += whole
                if session.generatedTokens >= session.maxNewTokens {
                    session.phase = "completed"
                    completed += 1
                }
            }
        }

        // Queued requests get admitted as lanes free up (max 4 concurrent).
        while !queued.isEmpty, prefilling.count + decoding.count < 4 {
            let session = queued.removeFirst()
            session.phase = "prefill"
            prefilling.append(session)
        }

        sessions.removeAll { $0.phase == "completed" }
        decodeTokensTotal += produced
        prefillTokensTotal += prefilledNow

        // KV pages and Metal memory follow the workload.
        let block = 128
        let activeTokens = sessions.reduce(0) { $0 + $1.promptProcessed + $1.generatedTokens }
        let activePages = activeTokens > 0 ? Int((Double(activeTokens) / Double(block)).rounded(.up)) : 0
        kvActivePages = min(activePages, kvPagesAllocated)
        let wave = 0.5 + 0.5 * sin(now / 45.0 + wavePhase)
        kvCachePages = Int(Double(kvPagesAllocated) * kvCacheFraction * (0.7 + 0.3 * wave))
        let load = min(1.0, (Double(activePages) + 512) / Double(kvPagesAllocated))
        let metal = metalBase + load * rng.uniform(6e9, 12e9)
        metalCurrent = metal
        metalPeak = max(metalPeak, metal)
        diskUsed += Double(produced) * 0.02

        liveDecodeTPS = dt > 0 ? Double(produced) / dt : decodeCapacity
        livePrefillTPS = dt > 0 ? Double(prefilledNow) / dt : 0
    }

    /// One raw /status body, advancing the simulation since the last call.
    func payload() -> [String: Any] {
        let uptime = ProcessInfo.processInfo.systemUptime
        let dt = max(0.05, min(10.0, uptime - lastPollUptime))
        lastPollUptime = uptime
        let now = Date().timeIntervalSince1970
        step(dt: dt, now: now)

        let sessions = self.sessions
        let queued = sessions.filter { $0.phase == "queued" }.count
        let prefillingCount = sessions.filter { $0.phase == "prefill" }.count
        let decodingCount = sessions.filter { $0.phase == "decode" }.count
        let ttft = rng.uniform(70, 160) + Double(queued) * 45 + Double(prefillingCount) * 30
        let itl = rng.uniform(1.8, 3.6) + (decodingCount > 2 ? 0.6 : 0.0)
        let page = 128
        let allocated = kvPagesAllocated
        let active = kvActivePages
        let cached = kvCachePages
        let free = max(0, allocated - active - cached)
        let metalCurrentBytes = Int(metalCurrent > 0 ? metalCurrent : metalBase)
        let govCharged = Int(Double(metalCurrentBytes) * 1.15)
        let govLimit = Int(Double(metalCurrentBytes) * 1.6)
        let stateEntries = Set(sessions.map { String($0.id.prefix(4)) }).count + 12

        // Built in annotated chunks: one giant literal exhausts the
        // expression type-checker.
        let admissionChunk: [String: Any] = [
            "waiting": 0, "waiting_memory": 0, "waiting_concurrency": queued,
        ]
        let gpuShareChunk: [String: Any] = ["percent": 90, "paused_ms": 0]
        let memoryActualChunk: [String: Any] = [
            "allocated_bytes": metalCurrentBytes,
            "current_bytes": metalCurrentBytes,
            "peak_bytes": Int(metalPeak),
        ]
        let governorChunk: [String: Any] = [
            "limit_bytes": govLimit,
            "charged_bytes": govCharged,
            "headroom_bytes": govLimit - govCharged,
            "system_pressure": "normal",
        ]
        let weightsChunk: [String: Any] = [
            "idle_release_seconds": 300,
            "released": false,
            "restoring": false,
            "restores": 1,
            "restore_failures": 0,
        ]
        let kvChunk: [String: Any] = [
            "block_tokens": page,
            "pages_allocated": allocated,
            "pages_active": active,
            "extents_active": max(1, active / 64),
            "active_bytes": active * page * 2048,
            "pages_cache": cached,
            "pages_free": free,
            "allocated_bytes": allocated * page * 2048,
            "reclaimable_bytes": cached * page * 2048,
        ]
        let stateChunk: [String: Any] = [
            "entries": stateEntries,
            "pinned": 2,
            "in_use": decodingCount,
            "bytes": decodingCount * 48 * 1024 * 1024,
            "active_lanes": decodingCount,
        ]
        let diskChunk: [String: Any] = [
            "used_bytes": Int(diskUsed),
            "limit_bytes": Int(diskLimit),
            "capacity_bytes": Int(diskLimit * 4),
            "written_last_hour_bytes": Int(diskUsed * 0.01),
            "written_last_day_bytes": Int(diskUsed * 0.2),
        ]
        let cacheChunk: [String: Any] = [
            "hit_rate": rng.uniform(0.55, 0.92),
            "token_hit_rate": rng.uniform(0.4, 0.85),
            "reused_tokens": Int(Double(prefillTokensTotal) * 0.6),
            "prompt_tokens": prefillTokensTotal,
        ]
        let schedulerChunk: [String: Any] = [
            "queued": queued,
            "waiting_resources": 0,
            "waiting_prefix": 0,
            "prefilling": prefillingCount,
            "decoding": decodingCount,
            "waiting_mask": 0,
            "prefill_batches": 100 + prefillingCount,
            "decode_batches": 500 + decodingCount,
        ]
        let requestsChunk: [String: Any] = [
            "submitted": submitted,
            "completed": completed,
            "cancelled": cancelled,
            "timed_out": timedOut,
            "failed": failed,
        ]
        let ttftChunk: [String: Any] = ["p50": ttft, "p95": ttft * 2.1, "samples": completed]
        let itlChunk: [String: Any] = ["p50": itl, "p95": itl * 2.4, "samples": decodeTokensTotal]
        let metricsChunk: [String: Any] = [
            "ttft_ms": ttftChunk,
            "itl_ms": itlChunk,
            "prefill_input_tokens": prefillTokensTotal,
            "prefill_wall_ms": Double(prefillTokensTotal) / prefillCapacity * 1000,
            "prefill_tokens_per_second": livePrefillTPS,
            "decode_output_tokens": decodeTokensTotal,
            "decode_wall_ms": (now - startedAt) * 1000,
            "decode_cycle_ms": 1000.0 / max(1.0, liveDecodeTPS),
            "decode_tokens_per_second": liveDecodeTPS,
            "drafted_tokens": Int(Double(decodeTokensTotal) * 2.4),
            "accepted_draft_tokens": Int(Double(decodeTokensTotal) * 2.1),
            "draft_acceptance_rate": rng.uniform(0.78, 0.93),
            "capacity_failures": 0,
            "metal_failures": 0,
        ]
        let metalChunk: [String: Any] = [
            "healthy": true, "failure_reason": "", "pipelines_created_while_serving": 0,
        ]
        let frontendChunk: [String: Any] = [
            "preparation_capacity": 8,
            "active": min(2, sessions.count),
            "waiting": 0,
        ]
        let instanceChunk: [String: Any] = [
            "id": "demo-\(index)",
            "pid": pid,
            "model": model,
            "host": "127.0.0.1",
            "port": 8000 + index,
            "started_at": startedAt,
        ]

        var payload: [String: Any] = [:]
        payload["schema_version"] = 7
        payload["ready"] = true
        payload["maximum_context_tokens"] = 131_072
        payload["memory_pressure"] = "nominal"
        payload["thermal_state"] = "nominal"
        payload["admission"] = admissionChunk
        payload["gpu_share"] = gpuShareChunk
        payload["memory_actual"] = memoryActualChunk
        payload["memory_governor"] = governorChunk
        payload["weights"] = weightsChunk
        payload["kv"] = kvChunk
        payload["state"] = stateChunk
        payload["disk"] = diskChunk
        payload["cache"] = cacheChunk
        payload["scheduler"] = schedulerChunk
        payload["active_requests"] = sessions.map { $0.json(now: now) }
        payload["requests"] = requestsChunk
        payload["metrics"] = metricsChunk
        payload["metal"] = metalChunk
        payload["frontend"] = frontendChunk
        payload["instance"] = instanceChunk
        return payload
    }
}

/// Poll-free source producing N simulated servers. Port of
/// `splashmon.demo.DemoSource`.
public actor DemoSource {
    /// Internal for tests (@testable); the public surface is `poll()`.
    var servers: [DemoServer]

    public init(count: Int = 2, seed: UInt64? = nil) {
        let base = seed ?? 12345
        servers = (0..<max(1, count)).map { DemoServer(index: $0, seed: base) }
    }

    public func poll() -> [ServerSnapshot] {
        servers.map { server in
            StatusParser.parse(
                url: server.url, label: server.label, payload: server.payload())
        }
    }
}