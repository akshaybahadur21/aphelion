import XCTest
@testable import AphelionCore

final class BackgroundBatteryRequestTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 2_000_000)

    func testQueuedRequestIsDistinctFromForegroundRequest() {
        let queued = BackgroundBatteryRequest(issuedAt: now).payload
        XCTAssertTrue(BackgroundBatteryRequest.isCurrent(queued, now: now))
        XCTAssertNil(BatteryReading(payload: queued))
        XCTAssertFalse(BackgroundBatteryRequest.isCurrent([BatteryCache.requestKey: BatteryCache.requestValue], now: now))
    }

    func testRejectsExpiredMalformedAndFutureRequests() {
        let expired = BackgroundBatteryRequest(issuedAt: now.addingTimeInterval(-3601)).payload
        let future = BackgroundBatteryRequest(issuedAt: now.addingTimeInterval(61)).payload
        XCTAssertFalse(BackgroundBatteryRequest.isCurrent(expired, now: now))
        XCTAssertFalse(BackgroundBatteryRequest.isCurrent(future, now: now))
        XCTAssertFalse(BackgroundBatteryRequest.isCurrent(
            [BatteryCache.requestKey: BackgroundBatteryRequest.value, BackgroundBatteryRequest.timeKey: Double.nan], now: now))
    }

    func testNewSamplesWinOverDuplicateOrDelayedDelivery() throws {
        let earlier = try XCTUnwrap(BatteryReading(percent: 80, state: .charging, measuredAt: now.addingTimeInterval(-60)))
        let latest = try XCTUnwrap(BatteryReading(percent: 75, state: .unplugged, measuredAt: now))
        let future = try XCTUnwrap(BatteryReading(percent: 73, state: .charging, measuredAt: now.addingTimeInterval(6)))
        XCTAssertTrue(latest.shouldReplace(nil, at: now))
        XCTAssertTrue(latest.shouldReplace(earlier, at: now))
        XCTAssertFalse(latest.shouldReplace(latest, at: now))
        XCTAssertFalse(earlier.shouldReplace(latest, at: now))
        XCTAssertFalse(future.shouldReplace(latest, at: now))
    }

    func testChangedBatteryOrChargingStateCanRefreshFace() throws {
        let initial = try XCTUnwrap(BatteryReading(percent: 75, state: .unplugged, measuredAt: now))
        let charging = try XCTUnwrap(BatteryReading(percent: 75, state: .charging, measuredAt: now))
        let lower = try XCTUnwrap(BatteryReading(percent: 74, state: .unplugged, measuredAt: now))
        let same = try XCTUnwrap(BatteryReading(percent: 75, state: .unplugged, measuredAt: now.addingTimeInterval(1)))
        XCTAssertTrue(initial.changesFaceValue(from: nil))
        XCTAssertTrue(charging.changesFaceValue(from: initial))
        XCTAssertTrue(lower.changesFaceValue(from: initial))
        XCTAssertFalse(same.changesFaceValue(from: initial))
    }
}

extension BackgroundBatteryRequestTests {
    func testScheduledReplyUsesDurableQueueWithoutComplicationBudget() {
        XCTAssertEqual(BackgroundBatteryReply.delivery(faceChanged: false, requestedInBackground: true,
                                                       complicationEnabled: true, priorityTransfersRemaining: 0), .queued)
        XCTAssertEqual(BackgroundBatteryReply.delivery(faceChanged: true, requestedInBackground: true,
                                                       complicationEnabled: false, priorityTransfersRemaining: 4), .queued)
        XCTAssertEqual(BackgroundBatteryReply.delivery(faceChanged: false, requestedInBackground: true,
                                                       complicationEnabled: true, priorityTransfersRemaining: 1), .complication)
    }

    func testPassiveEventsDoNotFillTheFallbackQueue() {
        XCTAssertEqual(BackgroundBatteryReply.delivery(faceChanged: true, requestedInBackground: false,
                                                       complicationEnabled: true, priorityTransfersRemaining: 1), .complication)
        XCTAssertEqual(BackgroundBatteryReply.delivery(faceChanged: true, requestedInBackground: false,
                                                       complicationEnabled: true, priorityTransfersRemaining: 0), .contextOnly)
        XCTAssertEqual(BackgroundBatteryReply.delivery(faceChanged: false, requestedInBackground: false,
                                                       complicationEnabled: true, priorityTransfersRemaining: 1), .contextOnly)
    }

    func testDurableReplyPreservesBatteryPayloadAndSampleTime() throws {
        let reading = try XCTUnwrap(BatteryReading(percent: 74, state: .charging, measuredAt: now))
        let queued = BackgroundBatteryReply.queuedPayload(for: reading)
        XCTAssertEqual(BatteryReading(payload: queued), reading)
        XCTAssertTrue(BackgroundBatteryReply.matches(queued))
        XCTAssertFalse(BackgroundBatteryReply.matches(reading.payload))
        XCTAssertFalse(BackgroundBatteryReply.matches(BackgroundBatteryRequest(issuedAt: now).payload))
        XCTAssertFalse(BackgroundBatteryReply.matches([BackgroundBatteryReply.markerKey: true]))
    }
}
