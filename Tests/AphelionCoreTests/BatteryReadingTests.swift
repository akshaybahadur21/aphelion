import Foundation
import XCTest
@testable import AphelionCore

final class BatteryReadingTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1100)

    func testSensorBoundsAndRounding() {
        XCTAssertNil(BatteryReading(level: -1, state: .unknown, measuredAt: now))
        XCTAssertNil(BatteryReading(level: .nan, state: .unknown, measuredAt: now))
        XCTAssertNil(BatteryReading(level: 1.1, state: .unknown, measuredAt: now))
        XCTAssertEqual(BatteryReading(level: 0, state: .unplugged, measuredAt: now)?.percent, 0)
        XCTAssertEqual(BatteryReading(level: 0.738, state: .charging, measuredAt: now)?.percent, 74)
        XCTAssertEqual(BatteryReading(level: 1, state: .full, measuredAt: now)?.percent, 100)
    }

    func testPropertyListMessageRoundTrip() throws {
        let reading = try XCTUnwrap(BatteryReading(percent: 74, state: .charging, measuredAt: now))
        let data = try PropertyListSerialization.data(fromPropertyList: reading.payload, format: .binary, options: 0)
        let decoded = try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        XCTAssertEqual(BatteryReading(payload: decoded), reading)
    }

    func testMalformedMessageIsNotAnEmptyBattery() {
        XCTAssertNil(BatteryReading(payload: [:]))
        XCTAssertNil(BatteryReading(payload: ["battery.percent": 110, "battery.state": "charging", "battery.measuredAt": 1.0]))
        XCTAssertNil(BatteryReading(payload: ["battery.percent": 74, "battery.state": "bad", "battery.measuredAt": 1.0]))
    }

    func testFreshnessAndClockSkew() throws {
        let reading = try XCTUnwrap(BatteryReading(percent: 74, state: .charging, measuredAt: now))
        XCTAssertTrue(reading.canShowCurrent(at: now.addingTimeInterval(30)))
        XCTAssertFalse(reading.canShowCurrent(at: now.addingTimeInterval(31)))
        XCTAssertFalse(reading.isPlausible(at: now.addingTimeInterval(-6)))
    }

    func testCachedReadingKeepsOriginalTimestamp() throws {
        let suite = "AphelionTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        XCTAssertNil(BatteryCache.read(from: defaults, now: now))
        let reading = try XCTUnwrap(BatteryReading(percent: 74, state: .charging, measuredAt: now))
        BatteryCache.write(reading, to: defaults)
        XCTAssertEqual(BatteryCache.read(from: defaults, now: now.addingTimeInterval(720)), reading)
        XCTAssertNil(BatteryCache.read(from: defaults, now: now.addingTimeInterval(-6)))
    }
}
