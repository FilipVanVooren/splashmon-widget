import Foundation
import SplashMonCore
import WidgetKit

/// What a widget renders: one server's display-ready cache (or the fleet
/// aggregate in Auto mode). Built from the App Group cache written by the
/// app; falls back to a direct `/status` fetch when the cache is stale or
/// missing, so widgets stay useful even if the app hasn't run in days.
struct SnapshotEntry: TimelineEntry, Equatable {
    enum Mode: Equatable {
        case server
        case fleet
        case missing(String)  // reason shown to the user
    }

    var date: Date
    var mode: Mode
    var server: ServerCache?
    var aggregate: FleetAggregate
    /// Per-server slices carried in fleet (Auto) mode.
    var fleetServers: [ServerCache]
    /// When the underlying data was captured (for the "as of" clock), distinct
    /// from `date`, which WidgetKit treats as validity-from and MUST be now.
    var capturedAt: Double?
    /// Label of the resolved target ("Auto", server label, custom URL).
    var targetLabel: String

    static var placeholder: SnapshotEntry {
        SnapshotEntry(
            date: .now, mode: .missing("Open SplashMon to add a server"),
            server: nil, aggregate: FleetAggregate(), fleetServers: [], targetLabel: "SplashMon")
    }

    init(
        date: Date = .now,
        mode: Mode,
        server: ServerCache? = nil,
        capturedAt: Double? = nil,
        aggregate: FleetAggregate = FleetAggregate(),
        fleetServers: [ServerCache] = [],
        targetLabel: String = "SplashMon"
    ) {
        self.date = date
        self.mode = mode
        self.server = server
        self.capturedAt = capturedAt
        self.aggregate = aggregate
        self.fleetServers = fleetServers
        self.targetLabel = targetLabel
    }

    /// Deep link tapped through to the app.
    var deepLink: URL {
        if case .server = mode, let urlString = server?.url,
           let encoded = urlString.addingPercentEncoding(
               withAllowedCharacters: CharacterSet.alphanumerics)
        {
            return URL(string: "\(SplashMonConstants.urlScheme)://server/\(encoded)")
                ?? URL(string: "\(SplashMonConstants.urlScheme)://fleet")!
        }
        return URL(string: "\(SplashMonConstants.urlScheme)://fleet")!
    }
}

/// Resolved polling target for a widget instance.
struct WidgetTarget: Equatable {
    var url: String
    var label: String
    var apiKey: String?
}

struct SnapshotTimelineProvider: AppIntentTimelineProvider {
    // MARK: Protocol surface

    func recommendations() -> [AppIntentRecommendation<SelectServerIntent>] { [] }

    func placeholder(in context: Context) -> SnapshotEntry { .placeholder }

    func snapshot(
        for configuration: SelectServerIntent, in context: Context
    ) async -> SnapshotEntry {
        await Self.buildEntry(for: configuration)
    }

    func timeline(
        for configuration: SelectServerIntent, in context: Context
    ) async -> Timeline<SnapshotEntry> {
        let entry = await Self.buildEntry(for: configuration)
        // Provider-scheduled entries don't consume the WidgetCenter reload
        // budget; ~1 minute keeps widgets visibly live without hammering.
        let next = entry.date.addingTimeInterval(60)
        return Timeline(entries: [entry], policy: .after(next))
    }

    // MARK: Entry building

    static func buildEntry(for configuration: SelectServerIntent) async -> SnapshotEntry {
        let monitorConfig = ConfigStore().load()
        let cacheStore = WidgetCacheStore()
        let now = Date().timeIntervalSince1970
        let cache = cacheStore.read()
        let target = resolveTarget(configuration: configuration, monitorConfig: monitorConfig)

        // 1) Specific server requested → cached slice when fresh.
        if let target {
            if let cache,
               let match = matchingServer(target, in: cache.servers),
               cacheStore.isFresh(cache, now: now)
            {
                return SnapshotEntry(
                    date: .now, mode: .server, server: match, capturedAt: cache.updatedAt,
                    aggregate: cache.aggregate, fleetServers: cache.servers,
                    targetLabel: target.label)
            }
            // 2) Stale/missing → self-sufficient direct fetch.
            if let fetched = await directFetch(target: target) {
                return SnapshotEntry(
                    date: .now, mode: .server, server: fetched, capturedAt: now,
                    aggregate: FleetAggregate(onlineCount: fetched.online ? 1 : 0, totalCount: 1,
                                              totalDecodeTPS: fetched.decodeTPSLive),
                    fleetServers: [fetched], targetLabel: target.label)
            }
            // Fetch failed; fall back to any cached slice however old.
            if let cache, let match = matchingServer(target, in: cache.servers) {
                return SnapshotEntry(
                    date: .now, mode: .server, server: match, capturedAt: cache.updatedAt,
                    aggregate: cache.aggregate, fleetServers: cache.servers,
                    targetLabel: target.label)
            }
            return SnapshotEntry(
                date: Date(timeIntervalSince1970: now),
                mode: .missing("Can't reach \(target.label) — open SplashMon to check settings"),
                server: nil, aggregate: FleetAggregate(), fleetServers: [], targetLabel: target.label)
        }

        // 3) Auto/fleet mode → cached aggregate (any reasonable age).
        if let cache, !cache.servers.isEmpty {
            let age = now - cache.updatedAt
            if age < 600 {
                return SnapshotEntry(
                    date: .now, mode: .fleet, capturedAt: cache.updatedAt,
                    aggregate: cache.aggregate, fleetServers: cache.servers,
                    targetLabel: "Auto (fleet)")
            }
            // Try fetching every configured server once, best effort.
            if let fetched = await directFetchAll(monitorConfig: monitorConfig) {
                let rebuilt = FleetCache.make(snapshots: fetched, now: now)
                return SnapshotEntry(
                    date: .now, mode: .fleet, capturedAt: now,
                    aggregate: rebuilt.aggregate, fleetServers: rebuilt.servers,
                    targetLabel: "Auto (fleet)")
            }
            return SnapshotEntry(
                date: .now, mode: .fleet, capturedAt: cache.updatedAt,
                aggregate: cache.aggregate, fleetServers: cache.servers,
                targetLabel: "Auto (fleet)")
        }
        return .placeholder
    }

    // MARK: Target resolution

    static func resolveTarget(
        configuration: SelectServerIntent, monitorConfig: MonitorConfig
    ) -> WidgetTarget? {
        guard let custom = configuration.customURL?
            .trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty
        else {
            return nil  // Auto / fleet mode
        }
        let base = try? normalizeURL(custom)
        return WidgetTarget(
            url: base?.base ?? custom, label: base?.label ?? custom,
            apiKey: configuration.customAPIKey)
    }

    static func matchingServer(_ target: WidgetTarget, in servers: [ServerCache]) -> ServerCache? {
        let targetBase = (try? normalizeURL(target.url))?.base ?? target.url
        return servers.first { server in
            server.url == target.url
                || ((try? normalizeURL(server.url))?.base == targetBase)
        }
    }

    // MARK: Direct fetches (widget-side fallback)

    static func directFetch(target: WidgetTarget) async -> ServerCache? {
        guard let client = try? SplashScreen(urls: [target.url], apiKey: target.apiKey) else {
            return nil
        }
        let snapshots = await client.poll()
        guard let snapshot = snapshots.first else { return nil }
        let cache = FleetCache.make(snapshots: [snapshot])
        return cache.servers.first
    }

    static func directFetchAll(monitorConfig: MonitorConfig) async -> [ServerSnapshot]? {
        guard !monitorConfig.servers.isEmpty,
              let client = try? SplashScreen(configured: monitorConfig.servers)
        else { return nil }
        let snapshots = await client.poll()
        return snapshots.isEmpty ? nil : snapshots
    }
}