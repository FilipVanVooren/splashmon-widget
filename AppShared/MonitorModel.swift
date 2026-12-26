import Foundation
import Observation
import SplashMonCore
import WidgetKit

/// The app's live instrument: polls every configured server on an interval,
/// keeps histories/sparklines, publishes to SwiftUI, and hands display-ready
/// snapshots to the widgets through the App Group cache.
///
/// Port of the polling loop in upstream's `ui/app.py::SplashmonApp`, minus
/// the Textual rendering.
@MainActor
@Observable
public final class MonitorModel {
    // MARK: Published state

    public private(set) var config: MonitorConfig
    public private(set) var snapshots: [ServerSnapshot] = []
    public private(set) var rates: [String: LiveRates] = [:]
    public private(set) var selectedURL: String?
    public private(set) var paused = false
    public private(set) var lastUpdated: Date?
    /// Fleet-wide decode TPS history (sum of per-server displayed rates),
    /// feeding the toolbar sparkline. Same 120-sample window as per-server.
    public private(set) var fleetSpark: [Double] = []
    /// Set when the server list itself is unusable (e.g. a malformed URL);
    /// surfaced in the sidebar instead of an endless “Connecting…”.
    public private(set) var configurationError: String?
    /// Set when something (menu bar, deep link) asks the UI to show settings.
    public var showSettings = false

    public let store = HistoryStore()
    public let configStore = ConfigStore()
    public let cacheStore = WidgetCacheStore()

    /// Selected server's history powers the sparklines in the detail view.
    public func history(for url: String?) -> ServerHistory? {
        guard let url else { return nil }
        return store.allHistories()[url]
    }

    public var selectedSnapshot: ServerSnapshot? {
        snapshots.first { $0.url == selectedURL } ?? snapshots.first
    }

    // MARK: Internals

    private var pollTask: Task<Void, Never>?
    private var demoSource: DemoSource?
    private var httpClient: SplashScreen?
    private var generation = 0
    private var lastWidgetReload: Double = 0
    /// Minimum spacing between WidgetCenter reloads (budget-friendly).
    private static let widgetReloadMinGap: Double = 120

    public init() {
        config = configStore.load()
        ensureSelection()
    }

    // MARK: Lifecycle

    public func start() {
        restartPoller()
    }

    public func stop() {
        pollTask?.cancel()
        pollTask = nil
    }

    /// Called by the scene layer when the app goes to the background: the
    /// widgets should pick up the freshest cache right around then.
    public func appDidEnterBackground() {
        scheduleWidgetReload(force: true)
    }

    public func setPaused(_ paused: Bool) {
        self.paused = paused
    }

    public func togglePaused() {
        paused.toggle()
    }

    public func select(url: String?) {
        selectedURL = url
    }

    /// Apply a edited configuration: persist, rebuild sources, refresh widgets.
    public func applyConfig(_ newConfig: MonitorConfig) {
        config = newConfig
        configStore.save(newConfig)
        ensureSelection()
        restartPoller()
        scheduleWidgetReload(force: true)
    }

    /// One immediate poll round (pull-to-refresh / toolbar button).
    public func refreshNow() async {
        await pollOnce()
    }

    // MARK: Deep links

    /// Handles `splashmon://fleet`, `splashmon://server/<encoded-url>` and
    /// `splashmon://settings` (widget taps, menu bar, shortcuts).
    public func handleURL(_ url: URL) {
        guard url.scheme == SplashMonConstants.urlScheme else { return }
        switch url.host {
        case SplashMonConstants.DeepLink.fleet:
            selectedURL = nil
            ensureSelection()
        case SplashMonConstants.DeepLink.server:
            // splashmon://server/http%3A%2F%2Fmac.local%3A8000 — the payload
            // is a fully percent-encoded URL after the host.
            let prefix = "\(SplashMonConstants.urlScheme)://server/"
            guard url.absoluteString.hasPrefix(prefix) else { return }
            let encoded = String(url.absoluteString.dropFirst(prefix.count))
            let decoded = encoded.removingPercentEncoding ?? encoded
            if !decoded.isEmpty {
                selectedURL = decoded.contains("://") ? decoded : "http://\(decoded)"
            }
            ensureSelection()
        case SplashMonConstants.DeepLink.settings:
            showSettings = true
        default:
            break
        }
    }

    // MARK: Polling

    private func restartPoller() {
        generation += 1
        pollTask?.cancel()
        fleetSpark = []
        let gen = generation
        if config.demoEnabled {
            httpClient = nil
            demoSource = DemoSource(count: config.clampedDemoCount)
            configurationError = nil
        } else {
            demoSource = nil
            do {
                httpClient = try SplashScreen(configured: config.servers)
                configurationError = nil
            } catch {
                httpClient = nil
                configurationError = error.localizedDescription
            }
        }
        pollTask = Task { [weak self] in
            await self?.runLoop(generation: gen)
        }
    }

    private func runLoop(generation gen: Int) async {
        while !Task.isCancelled {
            guard gen == generation else { return }
            if !paused {
                await pollOnce(gen: gen)
            }
            let nanoseconds = UInt64(max(0.05, config.clampedInterval) * 1_000_000_000)
            try? await Task.sleep(nanoseconds: nanoseconds)
        }
    }

    private func pollOnce(gen: Int? = nil) async {
        if let gen, gen != generation { return }
        let fetched: [ServerSnapshot]
        if let demoSource {
            fetched = await demoSource.poll()
        } else if let httpClient {
            fetched = await httpClient.poll()
        } else {
            fetched = []
        }
        guard gen.map({ $0 == generation }) ?? true else { return }
        guard !fetched.isEmpty else {
            // No servers configured: surface an empty fleet, keep selection sane.
            snapshots = []
            ensureSelection()
            return
        }
        rates = store.observeAll(fetched)
        snapshots = fetched
        lastUpdated = .now
        appendFleetSample()
        ensureSelection()
        publishToWidgets()
    }

    private func appendFleetSample() {
        var total = 0.0
        for snap in snapshots where snap.online {
            total += rates[snap.url]?.decodeTPS ?? snap.engine.decodeTPS ?? 0
        }
        fleetSpark.append(total)
        if fleetSpark.count > 120 {
            fleetSpark.removeFirst(fleetSpark.count - 120)
        }
    }

    private func ensureSelection() {
        if let selectedURL, snapshots.contains(where: { $0.url == selectedURL }) {
            return
        }
        selectedURL = snapshots.first(where: { $0.online })?.url ?? snapshots.first?.url
    }

    // MARK: Widget hand-off

    private func publishToWidgets() {
        let cache = FleetCache.make(snapshots: snapshots, histories: store.allHistories())
        try? cacheStore.write(cache)
        scheduleWidgetReload(force: false)
    }

    private func scheduleWidgetReload(force: Bool) {
        let now = Date().timeIntervalSince1970
        let minimumGap = force ? 0 : Self.widgetReloadMinGap
        guard now - lastWidgetReload >= minimumGap else { return }
        lastWidgetReload = now
        WidgetCenter.shared.reloadAllTimelines()
    }
}