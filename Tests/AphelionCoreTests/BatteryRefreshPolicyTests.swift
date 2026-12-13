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
    func testDeliveredSampleRestoresTheWatchAccentThenAgesOut() throws {
        let now = Date(timeIntervalSince1970: 10_000)
        let previous = try XCTUnwrap(BatteryReading(percent: 74, state: .unplugged, measuredAt: now.addingTimeInterval(-31)))
        let fresh = try XCTUnwrap(BatteryReading(percent: 74, state: .unplugged, measuredAt: now))
        XCTAssertFalse(WatchBatteryAccent.receiving(previous, at: now).isFresh(reading: previous, at: now))
        XCTAssertFalse(fresh.changesFaceValue(from: previous))
        let accent = WatchBatteryAccent.receiving(fresh, at: now)
        XCTAssertTrue(accent.isFresh(reading: fresh, at: now))
        XCTAssertFalse(accent.isFresh(reading: fresh, at: now.addingTimeInterval(31)))
        XCTAssertFalse(WatchBatteryAccent.muted.isFresh(reading: fresh, at: now))
    }

    func testIdenticalPercentageRenewsAnExpiredFaceAccentWithoutUnneededReloads() throws {
        let now = Date(timeIntervalSince1970: 10_000)
        let oldTime = now.addingTimeInterval(-900)
        let old = try XCTUnwrap(BatteryReading(percent: 74, state: .unplugged, measuredAt: oldTime))
        let cached = try XCTUnwrap(BatteryReading(percent: 74, state: .unplugged, measuredAt: now.addingTimeInterval(-15)))
        let fresh = try XCTUnwrap(BatteryReading(percent: 74, state: .unplugged, measuredAt: now))
        let refresh: WatchFaceRefresh = .every15Minutes
        XCTAssertFalse(fresh.changesFaceValue(from: cached))
        XCTAssertNil(FuelArcSnapshot.timeline(for: old, refresh: refresh, now: now)[0].progress)
        XCTAssertTrue(refresh.shouldRestoreAccent(lastRequestedSample: oldTime, newSample: now, now: now))
        XCTAssertEqual(FuelArcSnapshot.timeline(for: fresh, refresh: refresh, now: now)[0].progress, 0.74)
        XCTAssertFalse(refresh.shouldRestoreAccent(lastRequestedSample: now, newSample: now.addingTimeInterval(15),
                                                  now: now.addingTimeInterval(15)))
        XCTAssertFalse(refresh.shouldRestoreAccent(lastRequestedSample: nil, newSample: oldTime, now: now))
        XCTAssertTrue(refresh.shouldRestoreAccent(lastRequestedSample: nil, newSample: now, now: now))
    }

    func testWatchFaceUsesPreferredAccentWindowEvenWithChecksOff() {
        let sample = Date(timeIntervalSince1970: 10_000)
        XCTAssertEqual(WatchFaceRefresh.off.accentExpires(at: sample), sample.addingTimeInterval(1_800))
        XCTAssertEqual(WatchFaceRefresh.every60Minutes.accentExpires(at: sample), sample.addingTimeInterval(3_600))
    }

    func testWidgetCacheReloadRespectsPreferenceAndOff() {
        let now = Date(timeIntervalSince1970: 1_000)
        XCTAssertEqual(WatchFaceRefresh.every15Minutes.cacheReloadDate(now: now), now.addingTimeInterval(900))
        XCTAssertEqual(WatchFaceRefresh.every30Minutes.cacheReloadDate(now: now), now.addingTimeInterval(1_800))
        XCTAssertEqual(WatchFaceRefresh.every60Minutes.cacheReloadDate(now: now), now.addingTimeInterval(3_600))
        XCTAssertNil(WatchFaceRefresh.off.cacheReloadDate(now: now))
    }
}

extension BatteryRefreshPolicyTests {
    func testPairedPhoneGetsExplicitPreferenceIncludingOff() {
        for mode in WatchFaceRefresh.allCases {
            XCTAssertEqual(WatchFaceRefresh.companionPreference(mode.companionContext), mode)
        }
        XCTAssertNil(WatchFaceRefresh.companionPreference([:]))
        XCTAssertNil(WatchFaceRefresh.companionPreference(["battery.watchFaceRefresh.v1": "unknown-mode"]))
        XCTAssertNil(WatchFaceRefresh.companionPreference(["battery.watchFaceRefresh.v1": 15]))
    }

    func testPhoneSchedulesItsOwnWakeWithoutReplacingPendingWork() {
        let now = Date(timeIntervalSince1970: 10_000)
        for mode in WatchFaceRefresh.allCases where mode != .off {
            XCTAssertEqual(mode.phonePreferredDate(now: now, hasPendingRequest: false, lastSubmittedMode: mode),
                           now.addingTimeInterval(Double(mode.minutes! * 60)))
            XCTAssertNil(mode.phonePreferredDate(now: now, hasPendingRequest: true, lastSubmittedMode: mode))
        }
        XCTAssertEqual(WatchFaceRefresh.every15Minutes.phonePreferredDate(
            now: now, hasPendingRequest: true, lastSubmittedMode: .every30Minutes), now.addingTimeInterval(900))
        XCTAssertNil(WatchFaceRefresh.off.phonePreferredDate(
            now: now, hasPendingRequest: true, lastSubmittedMode: .every15Minutes))
    }
}
