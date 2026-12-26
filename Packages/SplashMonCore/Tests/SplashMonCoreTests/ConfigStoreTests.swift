import XCTest

@testable import SplashMonCore

/// App Group–backed configuration round-trips (isolated defaults suite per
/// test so nothing leaks between cases).
final class ConfigStoreTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUp() {
        suiteName = "SplashMonCoreTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
    }

    func testFreshInstallSeedsDefaultServer() {
        let store = ConfigStore(defaults: defaults)
        let config = store.load()
        XCTAssertEqual(config.servers.count, 1)
        XCTAssertEqual(config.servers.first?.url, SplashMonConstants.defaultServerURL)
        XCTAssertEqual(config.servers.first?.label, "local")
        XCTAssertEqual(config.pollIntervalSeconds, 2.0)
        XCTAssertFalse(config.demoEnabled)
    }

    func testSaveLoadRoundTripPreservesOrderAndKeys() {
        let store = ConfigStore(defaults: defaults)
        var config = MonitorConfig.initial
        config.servers = [
            ServerConfig(label: "studio", url: "mac-studio.local:8000", apiKey: "key-1"),
            ServerConfig(label: "laptop", url: "http://127.0.0.1:9000"),
        ]
        config.pollIntervalSeconds = 0.5
        config.demoEnabled = true
        config.demoServerCount = 3
        store.save(config)

        let loaded = ConfigStore(defaults: defaults).load()
        XCTAssertEqual(loaded.servers.map(\.label), ["studio", "laptop"])
        XCTAssertEqual(loaded.servers.first?.apiKey, "key-1")
        XCTAssertNil(loaded.servers.last?.apiKey)
        XCTAssertEqual(loaded.pollIntervalSeconds, 0.5)
        XCTAssertTrue(loaded.demoEnabled)
        XCTAssertEqual(loaded.demoServerCount, 3)
    }

    func testClampingMatchesUpstreamBounds() {
        var config = MonitorConfig.initial
        config.pollIntervalSeconds = 0.01
        XCTAssertEqual(config.clampedInterval, 0.25)
        config.pollIntervalSeconds = 99
        XCTAssertEqual(config.clampedInterval, 10)
        config.demoServerCount = 0
        XCTAssertEqual(config.clampedDemoCount, 1)
        config.demoServerCount = 99
        XCTAssertEqual(config.clampedDemoCount, 4)
    }

    func testCorruptPayloadFallsBackToInitial() {
        defaults.set(Data("garbage".utf8), forKey: MonitorConfig.schemaKey)
        let config = ConfigStore(defaults: defaults).load()
        XCTAssertEqual(config.servers.count, 1)
    }
}