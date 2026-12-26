import Foundation

/// Port of `splashmon.client.normalize_url`.
public struct NormalizedURL: Equatable, Sendable {
    public let base: String
    public let label: String
}

public enum SplashClientError: Error, LocalizedError {
    case invalid(String)

    public var errorDescription: String? {
        switch self {
        case .invalid(let message): return message
        }
    }
}

/// '127.0.0.1:8000' / 'http://host:8000/' -> ("http://host:8000", "host:8000").
/// Accepts bare host:port, adds http:// when no scheme is given, and strips
/// any path (Splash serves /status at the root only).
public func normalizeURL(_ raw: String) throws -> NormalizedURL {
    var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    if text.hasPrefix("unix:") {
        throw SplashClientError.invalid(
            "unix socket URLs are not supported yet (run splash serve on TCP)")
    }
    if !text.contains("://") {
        text = "http://" + text
    }
    guard let components = URLComponents(string: text),
          let host = components.host, !host.isEmpty
    else {
        throw SplashClientError.invalid("cannot understand server URL: \(raw)")
    }
    guard let scheme = components.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
        throw SplashClientError.invalid(
            "unsupported scheme in server URL: \(raw) (unix sockets are not supported yet)")
    }
    let portPart = components.port.map { ":\($0)" } ?? ""
    return NormalizedURL(base: "\(scheme)://\(host)\(portPart)", label: "\(host)\(portPart)")
}

/// Polls `/status` on every configured server concurrently. Port of
/// `splashmon.client.HttpSource`, with the same offline-error vocabulary.
public actor SplashScreen {
    public struct Target: Sendable {
        public let base: String
        public let label: String
        /// Per-server bearer token; falls back to the client-wide key.
        public let apiKey: String?
    }

    public private(set) var targets: [Target]
    private let apiKey: String?
    private let session: URLSession

    public init(urls: [String], apiKey: String? = nil) throws {
        self.targets = try urls.map { raw in
            let normalized = try normalizeURL(raw)
            return Target(base: normalized.base, label: normalized.label, apiKey: nil)
        }
        self.apiKey = (apiKey?.isEmpty == false) ? apiKey : nil
        self.session = Self.makeSession()
    }

    /// Upstream monitors one global key; the native app stores a key *per
    /// server*, so targets may carry their own.
    public init(configured servers: [ServerConfig]) throws {
        self.targets = try servers.map { server in
            let normalized = try normalizeURL(server.url)
            let key = server.apiKey.flatMap { $0.isEmpty ? nil : $0 }
            return Target(base: normalized.base, label: normalized.label, apiKey: key)
        }
        self.apiKey = nil
        self.session = Self.makeSession()
    }

    private static func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        // Upstream: httpx.Timeout(8.0, connect=4.0).
        configuration.timeoutIntervalForRequest = 8
        configuration.timeoutIntervalForResource = 30
        configuration.waitsForConnectivity = false
        return URLSession(configuration: configuration)
    }

    public var serverCount: Int { targets.count }

    /// One polling round: never throws — unreachable servers come back as
    /// offline snapshots, exactly like upstream.
    public func poll() async -> [ServerSnapshot] {
        await withTaskGroup(of: (Int, ServerSnapshot).self) { group in
            for (index, target) in targets.enumerated() {
                group.addTask { (index, await self.fetch(target: target)) }
            }
            var results = [ServerSnapshot?](repeating: nil, count: targets.count)
            for await (index, snapshot) in group {
                results[index] = snapshot
            }
            return results.compactMap { $0 }
        }
    }

    private func fetch(target: Target) async -> ServerSnapshot {
        let now = Date().timeIntervalSince1970
        guard let url = URL(string: target.base + "/status") else {
            return Self.offline(target, error: "cannot understand server URL", now: now)
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 8
        if let key = target.apiKey ?? apiKey {
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            return Self.offline(target, error: Self.describe(error), now: now)
        }
        guard let http = response as? HTTPURLResponse else {
            return Self.offline(target, error: "unexpected response", now: now)
        }
        switch http.statusCode {
        case 200:
            break
        case 401, 403:
            return Self.offline(
                target, error: "unauthorized (set API key in settings)", now: now)
        case 503:
            return Self.offline(target, error: "starting up", now: now)
        default:
            return Self.offline(target, error: "HTTP \(http.statusCode)", now: now)
        }
        guard let payload = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        else {
            return Self.offline(target, error: "invalid JSON from /status", now: now)
        }
        return StatusParser.parse(
            url: target.base, label: target.label, payload: payload, now: now)
    }

    static func offline(_ target: Target, error: String, now: Double) -> ServerSnapshot {
        ServerSnapshot(
            url: target.base, label: target.label, fetchedAt: now, online: false, error: error)
    }

    /// Mirrors upstream's `_describe_connection_error`: refused/unreachable/
    /// timeout wording the TUI shows in its tables.
    static func describe(_ error: Error) -> String {
        if let urlError = error as? URLError {
            switch urlError.code {
            case .cannotConnectToHost, .networkConnectionLost:
                return "connection refused — is splash serve running?"
            case .timedOut:
                return "timeout"
            case .cannotFindHost, .dnsLookupFailed:
                return "unreachable"
            default:
                let text = urlError.localizedDescription.lowercased()
                if text.contains("refused") || text.contains("connect") {
                    return "connection refused — is splash serve running?"
                }
                return "unreachable"
            }
        }
        return String(describing: type(of: error))
            .lowercased()
            .replacingOccurrences(of: "error", with: "")
    }
}