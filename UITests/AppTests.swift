import XCTest

/// Uses the app with the real servers. The tests do not depend on the traffic, which is different every time.
final class AppTests: XCTestCase {
    private static let springboard = "com.apple.springboard"

    /// Launches the app. The first time, it explains why it needs the location, and iOS asks for the permission.
    @MainActor
    private func launchApp() -> XCUIApplication {
        let app = XCUIApplication()
        app.launch()
        let continueButton = app.buttons["Continue"]
        if continueButton.waitForExistence(timeout: 10) {
            attachScreenshot(named: "Welcome")
            continueButton.tap()
            XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 5))
        }
        answerQuestion(with: "Allow While Using App")
        return app
    }

    /// iOS only asks for a permission the first time.
    @MainActor
    private func answerQuestion(with answer: String) {
        let button = XCUIApplication(bundleIdentifier: Self.springboard).buttons[answer]
        if button.waitForExistence(timeout: 10) { button.tap() }
    }

    override func setUp() { continueAfterFailure = false }

    @MainActor
    func testTabs() {
        let app = launchApp()
        // The first query, and one turn of the scope.
        attachScreenshot(named: "Radar with real traffic", after: 20)
        for name in ["Today", "Collection", "Friends"] {
            let tab = app.tabBars.buttons[name]
            XCTAssertTrue(tab.waitForExistence(timeout: 10), name)
            tab.tap()
            XCTAssertTrue(app.navigationBars[name].waitForExistence(timeout: 10), name)
        }
    }

    @MainActor
    func testReturnFromBackground() {
        let app = launchApp()
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 10) || app.state == .runningBackgroundSuspended)
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
    }

    @MainActor
    func testLiveActivity() throws {
        let app = launchApp()
        app.tabBars.buttons["Today"].tap()
        // The list of the aircraft is at the end of the page. Each row says how high the aircraft is in the sky.
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS ' high'")).firstMatch
        for _ in 0..<6 where !row.waitForExistence(timeout: 5) { app.swipeUp() }
        guard row.exists else { throw XCTSkip("There is no traffic at the moment.") }
        row.tap()
        let followButton = app.buttons["Follow"]
        XCTAssertTrue(followButton.waitForExistence(timeout: 10))
        followButton.tap()
        answerQuestion(with: "Allow")
        XCTAssertTrue(app.buttons["Stop following"].waitForExistence(timeout: 10))
        XCUIDevice.shared.press(.home)
        attachScreenshot(named: "Dynamic Island", after: 3)
        // The Notification Center shows the same as the Lock Screen.
        let homeScreen = XCUIApplication(bundleIdentifier: Self.springboard)
        let top = homeScreen.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0))
        top.press(forDuration: 0.1, thenDragTo: homeScreen.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.9)))
        attachScreenshot(named: "Live Activity", after: 2)
    }
}
