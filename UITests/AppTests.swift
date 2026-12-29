import XCTest

/// Uses the app in the simulator. The tests do not depend on the traffic, which is different every time.
final class AppTests: XCTestCase {
    /// Launches the app. The first time, it explains why it needs the location, and iOS asks for the permission.
    @MainActor
    private func launchApp() -> XCUIApplication {
        let app = XCUIApplication()
        app.launch()
        let continueButton = app.buttons["Continue"]
        if continueButton.waitForExistence(timeout: 2) {
            attachScreenshot(of: app, named: "Welcome")
            continueButton.tap()
            XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 5))
        }
        let allowButton = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow While Using App"]
        if allowButton.waitForExistence(timeout: 2) { allowButton.tap() }
        return app
    }

    @MainActor
    private func attachScreenshot(of app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    override func setUp() { continueAfterFailure = false }

    @MainActor
    func testTabs() {
        let app = launchApp()
        for name in ["Nearby", "Alerts", "Log", "Map"] {
            let tab = app.tabBars.buttons[name]
            XCTAssertTrue(tab.waitForExistence(timeout: 10), name)
            tab.tap()
            attachScreenshot(of: app, named: name)
        }
    }

    @MainActor
    func testMapGestures() {
        let app = launchApp()
        let map = app.otherElements["Map"].firstMatch
        XCTAssertTrue(map.waitForExistence(timeout: 10))
        map.swipeLeft()
        map.pinch(withScale: 3, velocity: 2)
        map.pinch(withScale: 0.3, velocity: -2)
        map.doubleTap()
        XCTAssertEqual(app.state, .runningForeground)
        attachScreenshot(of: app, named: "Map after the gestures")
    }

    @MainActor
    func testSearch() {
        let app = launchApp()
        app.tabBars.buttons["Search"].tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("KLAX")
        let result = app.staticTexts["Los Angeles International Airport"]
        XCTAssertTrue(result.waitForExistence(timeout: 10))
        result.tap()
        XCTAssertTrue(app.navigationBars["Los Angeles International Airport"].waitForExistence(timeout: 10))
    }

    @MainActor
    func testDeepLink() throws {
        let app = launchApp()
        app.open(try XCTUnwrap(URL(string: "nearbyaircraft://alerts")))
        XCTAssertTrue(app.navigationBars["Alerts"].waitForExistence(timeout: 10))
    }

    @MainActor
    func testReturnFromBackground() {
        let app = launchApp()
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 10) || app.state == .runningBackgroundSuspended)
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
    }
}
