import XCTest

@testable import SplashMonCore

/// Port of upstream tests/test_fmt.py.
final class FormattingTests: XCTestCase {
    func testHumanInt() {
        XCTAssertEqual(Formatting.humanInt(Double?.none), "-")
        XCTAssertEqual(Formatting.humanInt(0.0), "0")
        XCTAssertEqual(Formatting.humanInt(999.0), "999")
        XCTAssertEqual(Formatting.humanInt(1_234.0), "1.2K")
        XCTAssertEqual(Formatting.humanInt(12_345.0), "12.3K")
        XCTAssertEqual(Formatting.humanInt(12_345_678.0), "12.3M")
    }

    func testHumanBytes() {
        XCTAssertEqual(Formatting.humanBytes(Double?.none), "-")
        XCTAssertEqual(Formatting.humanBytes(512.0), "512B")
        XCTAssertEqual(Formatting.humanBytes(2048.0), "2.0KB")
        XCTAssertEqual(Formatting.humanBytes(31.2 * pow(1024, 3)), "31.2GB")
        XCTAssertEqual(Formatting.humanBytes(-1024.0), "-1.0KB")
    }

    func testHumanRate() {
        XCTAssertEqual(Formatting.humanRate(nil), "-")
        XCTAssertEqual(Formatting.humanRate(42.5), "42.5 t/s")
        XCTAssertEqual(Formatting.humanRate(412), "412 t/s")
        XCTAssertEqual(Formatting.humanRate(7_400), "7.4K t/s")
    }

    func testPercentAndMillis() {
        XCTAssertEqual(Formatting.percent(nil), "-")
        XCTAssertEqual(Formatting.percent(0.623), "62%")
        XCTAssertEqual(Formatting.percent(0.623, digits: 1), "62.3%")
        XCTAssertEqual(Formatting.millis(nil), "-")
        XCTAssertEqual(Formatting.millis(2.4), "2.4ms")
        XCTAssertEqual(Formatting.millis(118), "118ms")
        XCTAssertEqual(Formatting.millis(1_500), "1.50s")
    }

    func testDuration() {
        XCTAssertEqual(Formatting.duration(nil), "-")
        XCTAssertEqual(Formatting.duration(45), "45s")
        XCTAssertEqual(Formatting.duration(125), "2m05s")
        XCTAssertEqual(Formatting.duration(3 * 3600 + 4 * 60), "3h04m")
        XCTAssertEqual(Formatting.duration(2 * 86_400), "2d00h")
    }

    func testRelativeAge() {
        // The footer freshness string must never render "now ago" again.
        let now = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertEqual(
            Formatting.relativeAge(of: now.addingTimeInterval(-0.5), now: now), "just now")
        XCTAssertEqual(
            Formatting.relativeAge(of: now.addingTimeInterval(-42), now: now), "42s ago")
        XCTAssertEqual(
            Formatting.relativeAge(of: now.addingTimeInterval(-7 * 60), now: now), "7m ago")
        XCTAssertEqual(
            Formatting.relativeAge(of: now.addingTimeInterval(-(2 * 3600 + 5 * 60)), now: now),
            "2h 05m ago")
        // Clock skew guard: future timestamps clamp, never go negative.
        XCTAssertEqual(
            Formatting.relativeAge(of: now.addingTimeInterval(30), now: now), "just now")
    }

    func testOptionalCounterOverloads() {
        // The Int? convenience overloads used straight from parsed snapshots.
        let pages: Int? = 1_500
        let missing: Int? = nil
        XCTAssertEqual(Formatting.humanInt(pages), "1.5K")
        XCTAssertEqual(Formatting.humanInt(missing), "-")
        let bytes: Int? = 2 * 1024 * 1024
        XCTAssertEqual(Formatting.humanBytes(bytes), "2.0MB")
        XCTAssertEqual(Formatting.humanBytes(missing), "-")  // Int? overload
    }
}
