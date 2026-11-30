import XCTest

final class AnalyticsUITests: XCTestCase {
    func testConsentForegroundDeliveryAndOptOut() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-analytics-reset-consent"]
        app.launch()
        XCTAssertTrue(app.buttons["허용 안 함"].waitForExistence(timeout: 30))
        app.buttons["허용 안 함"].tap()
        let settings = app.buttons["analytics.settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 15)); settings.tap()
        let toggle = app.switches["analytics.consent"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5)); XCTAssertEqual(toggle.value as? String, "0")
        // SwiftUI Form exposes the whole labeled row as a switch. Its center is
        // the label; touch the trailing native control and verify the choice.
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertEqual(toggle.value as? String, "1", "Analytics requires explicit opt-in before any delivery")
        let delivered = app.staticTexts["analytics.delivered"]
        XCTAssertTrue(delivered.waitForExistence(timeout: 5))
        let delivery = expectation(for: NSPredicate(format: "label MATCHES %@", "전송 확인 [1-9][0-9]*건"), evaluatedWith: delivered)
        XCTAssertEqual(XCTWaiter().wait(for: [delivery], timeout: 45), .completed, "Delivery: " + app.staticTexts["analytics.status"].label)
        app.buttons["닫기"].tap()
        app.buttons["main-tab-식당"].tap()
        // Real foreground time and navigation, never generated production fixtures.
        Thread.sleep(forTimeInterval: 3)
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 3)
        app.activate()
        // Tab roots remain in the accessibility tree. Scope this to the visible
        // dining navigation bar instead of selecting the hidden home button.
        let diningSettings = app.navigationBars["식당"].buttons["analytics.settings"]
        XCTAssertTrue(diningSettings.waitForExistence(timeout: 10))
        XCTAssertTrue(diningSettings.isHittable)
        diningSettings.tap()
        XCTAssertTrue(toggle.waitForExistence(timeout: 5)); toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertEqual(toggle.value as? String, "0")
        let screenshot = XCTAttachment(screenshot: app.screenshot()); screenshot.name = "analytics-opt-out-after-live-delivery"; screenshot.lifetime = .keepAlways; add(screenshot)
    }
}
