import Foundation
import XCTest
@testable import AphelionCore

final class FuelArcSnapshotTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 10_000)

    func testRecentSampleTransitionsToLastKnownWithoutChangingTheReading() throws {
        let reading = try XCTUnwrap(BatteryReading(percent: 74, state: .charging, measuredAt: now.addingTimeInterval(-300)))
        for (refresh, delay) in [(WatchFaceRefresh.every15Minutes, 600.0), (.every30Minutes, 1_500.0),
                                 (.every60Minutes, 3_300.0), (.off, 1_500.0)] {
            let entries = FuelArcSnapshot.timeline(for: reading, refresh: refresh, now: now)
            XCTAssertEqual(entries.map(\.date), [now, now.addingTimeInterval(delay)])
            XCTAssertEqual(entries.map(\.age), [.recent, .lastKnown])
            XCTAssertEqual(entries.map(\.reading), [reading, reading])
            XCTAssertEqual(entries.first?.progress, 0.74)
            XCTAssertNil(entries.last?.progress)
        }
    }

    func testSampleExactlyAtAgeLimitIsAlreadyLastKnown() throws {
        let reading = try XCTUnwrap(BatteryReading(percent: 100, state: .full, measuredAt: now.addingTimeInterval(-900)))
        let entries = FuelArcSnapshot.timeline(for: reading, refresh: .every15Minutes, now: now)
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries[0].age, .lastKnown)
        XCTAssertEqual(entries[0].reading?.percent, 100)
        XCTAssertNil(entries[0].progress)
    }

    func testMissingSamplesAreDistinctFromZeroBattery() throws {
        let missing = FuelArcSnapshot.timeline(for: nil, refresh: .every30Minutes, now: now)
        XCTAssertEqual(missing[0].age, .unavailable)
        XCTAssertNil(missing[0].reading)
        let zero = try XCTUnwrap(BatteryReading(percent: 0, state: .unplugged, measuredAt: now))
        let empty = FuelArcSnapshot.timeline(for: zero, refresh: .every30Minutes, now: now)
        XCTAssertEqual(empty[0].age, .recent)
        XCTAssertEqual(empty[0].progress, 0)
    }

    func testBoltExpiresWithoutChangingThePercentageOrSamplingAgain() throws {
        let reading = try XCTUnwrap(BatteryReading(percent: 80, state: .charging, measuredAt: now))
        let entries = FuelArcSnapshot.timeline(for: reading, refresh: .every30Minutes, now: now)
        XCTAssertEqual(entries.map(\.date), [now, now.addingTimeInterval(300), now.addingTimeInterval(1_800)])
        XCTAssertEqual(entries.map(\.showsCharging), [true, false, false])
        XCTAssertEqual(entries.map(\.progress), [0.8, 0.8, nil])
        XCTAssertEqual(entries.map(\.reading), [reading, reading, reading])
    }

    func testBoltRequiresARecentChargingSample() throws {
        for state in ChargeState.allCases {
            let reading = try XCTUnwrap(BatteryReading(percent: 80, state: state, measuredAt: now))
            let entries = FuelArcSnapshot.timeline(for: reading, refresh: .every15Minutes, now: now)
            XCTAssertEqual(entries.first?.showsCharging, state == .charging)
        }
        let older = try XCTUnwrap(BatteryReading(percent: 80, state: .charging, measuredAt: now.addingTimeInterval(-300)))
        let entries = FuelArcSnapshot.timeline(for: older, refresh: .every15Minutes, now: now)
        XCTAssertEqual(entries.first?.age, .recent)
        XCTAssertEqual(entries.map(\.showsCharging), [false, false])
    }

    func testImplausibleFutureSampleDoesNotDrawAnArc() throws {
        let reading = try XCTUnwrap(BatteryReading(percent: 74, state: .unplugged, measuredAt: now.addingTimeInterval(60)))
        let entries = FuelArcSnapshot.timeline(for: reading, refresh: .every30Minutes, now: now)
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries[0].age, .unavailable)
        XCTAssertNil(entries[0].progress)
    }
}
