import XCTest
@testable import CampusCore

final class AnalyticsStateTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    func make() -> AnalyticsState { AnalyticsState(version: "1.1.3", environment: "qa") }
    func testNoCollectionBeforeConsentAndPurgeOnOptOut() {
        let a = make(); a.resume("home", elapsed: 0, wall: now); a.tick(elapsed: 30, wall: now)
        XCTAssertTrue(a.queue.isEmpty); XCTAssertTrue(a.visitor.isEmpty)
        a.setConsent(true, elapsed: 30, wall: now); XCTAssertEqual(a.queue.count, 2)
        a.setConsent(false, elapsed: 31, wall: now); XCTAssertTrue(a.queue.isEmpty); XCTAssertTrue(a.visitor.isEmpty)
    }
    func testDurationExcludesBackgroundAndAttributesScreenBeforeTransition() {
        let a = make(); a.setConsent(true, elapsed: 0, wall: now); a.resume("home", elapsed: 0, wall: now)
        a.changeScreen("dining", elapsed: 12, wall: now); a.pause(elapsed: 17, wall: now)
        a.tick(elapsed: 77, wall: now); a.resume("dining", elapsed: 77, wall: now)
        XCTAssertEqual(a.queue.filter { $0.name == "engagement" }.map(\.seconds), [12, 5])
        XCTAssertEqual(a.queue.filter { $0.name == "engagement" }.map(\.screen), ["home", "dining"])
        XCTAssertEqual(a.queue.filter { $0.name == "session_start" }.count, 1)
        a.pause(elapsed: 78, wall: now); a.resume("home", elapsed: 1879, wall: now)
        XCTAssertEqual(a.queue.filter { $0.name == "session_start" }.count, 2)
    }
    func testIdentitySwitchAndDelayedAcknowledgementCannotMixAccounts() {
        let a = make(); a.setConsent(true, elapsed: 0, wall: now); a.resume("home", elapsed: 0, wall: now)
        let sent = Set(a.queue.map(\.id)), visitor = a.visitor
        a.identity(UUID().uuidString, elapsed: 3, wall: now); a.acknowledge(sent)
        XCTAssertNotEqual(a.visitor, visitor); XCTAssertEqual(a.queue.count, 2)
        XCTAssertTrue(a.queue.allSatisfy { $0.owner == a.owner && $0.payload["user_id"] == nil })
    }
    func testEncryptedHostPersistenceRetainsRetryIDsAndExpiresAfter24Hours() {
        let a = make(); a.setConsent(true, elapsed: 0, wall: now); a.resume("settings", elapsed: 0, wall: now)
        let b = make(); b.setConsent(true, elapsed: 0, wall: now); b.restore(a.persisted(), wall: now)
        XCTAssertEqual(a.queue.map(\.id), b.queue.map(\.id)); XCTAssertEqual(a.visitor, b.visitor)
        XCTAssertTrue(b.batch(wall: now.addingTimeInterval(86401)).isEmpty)
    }
    func testSuspendedTimerCannotInventUnboundedUsage() {
        let a = make(); a.setConsent(true, elapsed: 0, wall: now); a.resume("home", elapsed: 0, wall: now)
        a.tick(elapsed: 6000, wall: now); XCTAssertEqual(a.queue.last?.seconds, 60)
    }
}
