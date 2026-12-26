import Foundation

/// One monitored server as configured by the user.
public struct ServerConfig: Codable, Sendable, Identifiable, Hashable {
    public var id: String
    public var label: String
    public var url: String
    /// Bearer token for authenticated servers. v1 stores it in App Group
    /// defaults (plaintext in the sandbox container); the v2 path is a shared
    /// Keychain access group — see docs/PLAN.md §7.
    public var apiKey: String?

    public init(
        id: String = UUID().uuidString,
        label: String,
        url: String,
        apiKey: String? = nil
    ) {
        self.id = id
        self.label = label
        self.url = url
        self.apiKey = apiKey
    }
}

/// User configuration shared between the app and the widget extensions via
/// App Group defaults. Mirrors the upstream CLI flags (--url/--api-key/
/// --interval/--demo).
public struct MonitorConfig: Codable, Sendable {
    public static let schemaKey = "splashmon.monitor.config"

    public var servers: [ServerConfig]
    public var pollIntervalSeconds: Double
    public var demoEnabled: Bool
    public var demoServerCount: Int

    public init(
        servers: [ServerConfig],
        pollIntervalSeconds: Double = 2.0,
        demoEnabled: Bool = false,
        demoServerCount: Int = 2
    ) {
        self.servers = servers
        self.pollIntervalSeconds = pollIntervalSeconds
        self.demoEnabled = demoEnabled
        self.demoServerCount = demoServerCount
    }

    /// Fresh-install default: one server on the standard local port, matching
    /// `splashmon` with no arguments.
    public static var initial: MonitorConfig {
        MonitorConfig(servers: [
            ServerConfig(label: "local", url: SplashMonConstants.defaultServerURL)
        ])
    }

    public var clampedInterval: Double {
        min(10, max(0.25, pollIntervalSeconds))
    }

    public var clampedDemoCount: Int {
        min(4, max(1, demoServerCount))
    }
}

/// Persistence for `MonitorConfig`. Uses the App Group suite when available
/// (app ↔ widgets), falling back to standard defaults elsewhere so unit tests
/// can inject an isolated suite.
public struct ConfigStore {
    public let defaults: UserDefaults

    public init(defaults: UserDefaults? = nil) {
        if let defaults {
            self.defaults = defaults
        } else if let suite = UserDefaults(
            suiteName: SplashMonConstants.appGroupID)
        {
            self.defaults = suite
        } else {
            self.defaults = .standard
        }
    }

    public func load() -> MonitorConfig {
        guard let data = defaults.data(forKey: MonitorConfig.schemaKey),
              let config = try? JSONDecoder().decode(MonitorConfig.self, from: data)
        else {
            return .initial
        }
        return config
    }

    public func save(_ config: MonitorConfig) {
        guard let data = try? JSONEncoder().encode(config) else { return }
        defaults.set(data, forKey: MonitorConfig.schemaKey)
        defaults.synchronize()
    }

    /// Convenience: the URL/apiKey pair for a given configured server.
    public func target(for server: ServerConfig) -> (url: String, apiKey: String?) {
        (server.url, server.apiKey)
    }
}
