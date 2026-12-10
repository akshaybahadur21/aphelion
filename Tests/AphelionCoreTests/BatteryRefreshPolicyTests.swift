import Foundation
import XCTest
@testable import AphelionCore

final class BatteryRefreshPolicyTests: XCTestCase {
    func testChoicesAndDefaults() {
        XCTAssertEqual(InAppRefresh.defaultValue.interval, .seconds(15))
        XCTAssertEqual(InAppRefresh.every30Seconds.interval, .seconds(30))
        XCTAssertNil(InAppRefresh.onOpenOnly.interval)
        XCTAssertEqual(WatchFaceRefresh(storedValue: nil), .every30Minutes)
        XCTAssertEqual(WatchFaceRefresh(storedValue: "obsolete-value"), .every30Minutes)
        XCTAssertEqual(WatchFaceRefresh(storedValue: "off"), .off)
    }

    func testPreferredWatchWakeAndOff() {
        let now = Date(timeIntervalSince1970: 1_000)
        for (mode, minutes) in [(WatchFaceRefresh.every15Minutes, 15), (.every30Minutes, 30), (.every60Minutes, 60)] {
            XCTAssertEqual(mode.preferredDate(now: now, pending: nil, pendingMode: nil),
                           now.addingTimeInterval(TimeInterval(60 * minutes)))
        }
        XCTAssertNil(WatchFaceRefresh.off.preferredDate(now: now, pending: nil, pendingMode: nil))
    }

    func testReopeningDoesNotPostponePendingWakeButChangingIntervalReplacesIt() {
        let now = Date(timeIntervalSince1970: 1_000)
        let pending = now.addingTimeInterval(900)
        XCTAssertNil(WatchFaceRefresh.every15Minutes.preferredDate(now: now, pending: pending, pendingMode: .every15Minutes))
        XCTAssertEqual(WatchFaceRefresh.every30Minutes.preferredDate(now: now, pending: pending, pendingMode: .every15Minutes),
                       now.addingTimeInterval(1_800))
        XCTAssertEqual(WatchFaceRefresh.every15Minutes.preferredDate(now: now, pending: now, pendingMode: .every15Minutes),
                       now.addingTimeInterval(900))
    }

    @MainActor
    func testPollingWaitsAndRechecksForegroundBeforeSampling() async {
        var interactive = true
        var waits: [Duration] = []
        var samples = 0
        await InAppRefresh.every15Seconds.poll(sleep: { interval in
            waits.append(interval)
            if waits.count == 2 { interactive = false }
        }, isInteractive: { interactive }, sample: { samples += 1 })
        XCTAssertEqual(waits, [.seconds(15), .seconds(15)])
        XCTAssertEqual(samples, 1)
    }

    @MainActor
    func testOnOpenOnlyDoesNotStartAPollLoop() async {
        await InAppRefresh.onOpenOnly.poll(sleep: { _ in
            XCTFail("On open only must not wait for periodic refresh")
        }, isInteractive: { true }, sample: {
            XCTFail("The caller handles sampling on open")
        })
    }

    @MainActor
    func testCancellationDuringSleepDoesNotSample() async {
        await InAppRefresh.every30Seconds.poll(sleep: { interval in
            XCTAssertEqual(interval, .seconds(30))
            throw CancellationError()
        }, isInteractive: { true }, sample: {
            XCTFail("A cancelled loop must not request another battery reading")
        })
    }
}

extension BatteryRefreshPolicyTests {
    func testWidgetCacheReloadRespectsPreferenceAndOff() {
        let now = Date(timeIntervalSince1970: 1_000)
        XCTAssertEqual(WatchFaceRefresh.every15Minutes.cacheReloadDate(now: now), now.addingTimeInterval(900))
        XCTAssertEqual(WatchFaceRefresh.every30Minutes.cacheReloadDate(now: now), now.addingTimeInterval(1_800))
        XCTAssertEqual(WatchFaceRefresh.every60Minutes.cacheReloadDate(now: now), now.addingTimeInterval(3_600))
        XCTAssertNil(WatchFaceRefresh.off.cacheReloadDate(now: now))
    }
}
