import XCTest

/// Opens the pages of the demo and takes a picture of each. The traffic is the same every time. The dates, the goals of the day and
/// the map, which comes from the real server, are not.
final class PageTests: XCTestCase {
    /// The demo lives through some weeks first.
    private static let startDuration: TimeInterval = 120

    override func setUp() { continueAfterFailure = false }

    @MainActor
    private func launchDemo() -> XCUIApplication {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: Self.startDuration))
        return app
    }

    /// Opens what a widget, a notification, a control or Siri opens, and waits for something on that page.
    @MainActor
    private func open(_ link: String, in app: XCUIApplication, waitingFor element: XCUIElement) throws {
        app.open(try XCTUnwrap(URL(string: "nearbyaircraft://" + link)))
        // It is not certain that iOS keeps the app that is running.
        XCTAssertTrue(element.waitForExistence(timeout: Self.startDuration), link)
    }

    @MainActor
    private func tap(_ element: XCUIElement, _ name: String) {
        XCTAssertTrue(element.firstMatch.waitForExistence(timeout: 15), name)
        element.firstMatch.tap()
    }

    /// SwiftUI joins the texts in a button. The first one is the name of what it opens.
    @MainActor
    private func button(beginningWith name: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
    }

    @MainActor
    private func isOnScreen(_ element: XCUIElement) -> Bool { element.exists && element.isHittable }

    @MainActor
    private func openTab(_ name: String, in app: XCUIApplication) {
        let tab = app.tabBars.buttons[name]
        // After scrolling down, there is only the current tab.
        for _ in 0..<3 where !isOnScreen(tab) { app.swipeDown() }
        tap(tab, name)
    }

    /// Scrolls down until something is on the screen, and taps it.
    @MainActor
    private func scroll(to element: XCUIElement, _ name: String, in app: XCUIApplication) {
        for _ in 0..<8 where !isOnScreen(element.firstMatch) { app.swipeUp() }
        tap(element, name)
    }

    /// Pulls a page down at its upper edge.
    @MainActor
    private func closePage(in app: XCUIApplication) { drag(from: 0.1, to: 0.95, in: app) }

    /// Some pages open with half of the height, and only become larger when somebody scrolls for the first time.
    @MainActor
    private func scrollPage(in app: XCUIApplication) { for _ in 0..<2 { drag(from: 0.85, to: 0.15, in: app) } }

    /// - Parameters:
    ///   - start: As a share of the height of the screen.
    ///   - end: As a share of the height of the screen.
    @MainActor
    private func drag(from start: Double, to end: Double, in app: XCUIApplication) {
        let point = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: start))
        point.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: end)))
    }

    @MainActor
    func testRadar() throws {
        let app = launchDemo()
        // One turn of the beam.
        attachScreenshot(named: "Radar", after: 15)
        tap(app.buttons["Map"], "Map")
        let map = app.otherElements["Map"].firstMatch
        XCTAssertTrue(map.waitForExistence(timeout: 10))
        attachScreenshot(named: "Map", after: 8)
        tap(app.buttons["Filter"], "Filter")
        attachScreenshot(named: "Filter")
        // Only one page can be open. A new one takes its place, also if it comes from the map behind it.
        try open("aircraft/ac0003", in: app, waitingFor: app.navigationBars["N510PD"])
        tap(app.buttons["Filter"], "Filter")
        XCTAssertTrue(app.navigationBars["Filter"].waitForExistence(timeout: 10))
        app.navigationBars["Filter"].swipeDown(velocity: .fast)
        map.swipeLeft()
        map.pinch(withScale: 3, velocity: 2)
        map.pinch(withScale: 0.3, velocity: -2)
        map.doubleTap()
        attachScreenshot(named: "Map after the gestures", after: 5)
        XCTAssertEqual(app.state, .runningForeground)
        tap(app.buttons["Playback"], "Playback")
        attachScreenshot(named: "Recordings")
        tap(app.collectionViews.cells.firstMatch, "The first recording")
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 15))
        attachScreenshot(named: "Playback", after: 3)
    }

    @MainActor
    func testToday() {
        let app = launchDemo()
        openTab("Today", in: app)
        attachScreenshot(named: "Today", after: 10)
        for name in ["Picture of the day", "Upper air and contrails"] {
            scroll(to: app.buttons[name], name, in: app)
            attachScreenshot(named: name, after: 5)
            closePage(in: app)
        }
        app.swipeUp()
        attachScreenshot(named: "Today, further down")
        scroll(to: app.buttons["All events"], "All events", in: app)
        attachScreenshot(named: "Events")
        // The map shows where that is, and selects the aircraft.
        tap(button(beginningWith: "Formation", in: app), "Formation")
        XCTAssertTrue(app.buttons["Keep in the center"].waitForExistence(timeout: 10))
        attachScreenshot(named: "Event on the map", after: 5)
    }

    @MainActor
    func testCollection() {
        let app = launchDemo()
        openTab("Collection", in: app)
        attachScreenshot(named: "Collection")
        app.swipeUp()
        attachScreenshot(named: "Collection, further down")
        app.swipeDown()
        tap(app.buttons["Next set"], "Next set")
        attachScreenshot(named: "Set")
        tap(app.buttons["Log"], "Log")
        attachScreenshot(named: "Log")
    }

    @MainActor
    func testFriendsAndSettings() {
        let app = launchDemo()
        openTab("Friends", in: app)
        attachScreenshot(named: "Friends")
        // It is below the friends around the user.
        scroll(to: app.buttons["Invite friends"], "Invite friends", in: app)
        XCTAssertTrue(app.buttons["Send the link"].waitForExistence(timeout: 10))
        attachScreenshot(named: "Invitation")
        // This page leaves the upper quarter free.
        drag(from: 0.33, to: 0.95, in: app)
        app.swipeUp()
        attachScreenshot(named: "Friends, further down")
        openTab("Today", in: app)
        tap(app.buttons["Settings"], "Settings")
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 10))
        attachScreenshot(named: "Settings")
        app.swipeUp()
        attachScreenshot(named: "Settings, further down")
    }

    @MainActor
    func testSearch() {
        let app = launchDemo()
        openTab("Search", in: app)
        let field = app.searchFields.firstMatch
        tap(field, "Search field")
        field.typeText("San Francisco")
        attachScreenshot(named: "Search", after: 3)
        let name = "San Francisco International Airport"
        tap(button(beginningWith: name, in: app), name)
        XCTAssertTrue(app.navigationBars[name].waitForExistence(timeout: 10))
        attachScreenshot(named: "Airport", after: 5)
        scrollPage(in: app)
        attachScreenshot(named: "Airport, further down")
    }

    @MainActor
    func testLinks() throws {
        let app = launchDemo()
        try open("alerts", in: app, waitingFor: app.navigationBars["Alerts"])
        attachScreenshot(named: "Alerts", after: 3)
        tap(app.buttons["New rule"], "New rule")
        XCTAssertTrue(app.navigationBars["Rule"].waitForExistence(timeout: 10))
        attachScreenshot(named: "Rule")
        closePage(in: app)
        for (link, title) in [
            ("sounds", "Sound"), ("station", "Space Station"), ("card/B738", "Boeing 737-800"),
        ] {
            try open(link, in: app, waitingFor: app.navigationBars[title])
            attachScreenshot(named: title, after: 3)
            closePage(in: app)
        }
        // The second one is the helicopter above the city.
        for (link, title) in [("widgets", "Outside of the app"), ("aircraft/ac0003", "N510PD")] {
            try open(link, in: app, waitingFor: app.navigationBars[title])
            attachScreenshot(named: title, after: 3)
            scrollPage(in: app)
            attachScreenshot(named: "\(title), further down")
            // Back to the top, where a page can be closed.
            for _ in 0..<2 { app.swipeDown() }
            closePage(in: app)
        }
    }

    /// The sight covers everything, so iOS has to close a page before it can open the sight, and the other way round.
    @MainActor
    func testSight() throws {
        let app = launchDemo()
        let shutter = app.buttons["Take a photo"]
        try open("alerts", in: app, waitingFor: app.navigationBars["Alerts"])
        // The sheet stays open, and shows the other page.
        try open("card/B738", in: app, waitingFor: app.navigationBars["Boeing 737-800"])
        XCTAssertFalse(app.navigationBars["Alerts"].exists)
        try open("sight", in: app, waitingFor: shutter)
        attachScreenshot(named: "Sight", after: 3)
        shutter.tap()
        tap(app.buttons["The last photo"], "The last photo")
        attachScreenshot(named: "Photo", after: 3)
        try open("card/B738", in: app, waitingFor: app.navigationBars["Boeing 737-800"])
        try open("sight", in: app, waitingFor: shutter)
        tap(app.buttons["I see it"], "I see it")
        // The page shows the card that the user has completed.
        let isSeenCard = NSPredicate(format: "label ENDSWITH ', Seen'")
        let card = app.descendants(matching: .any).matching(isSeenCard).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        attachScreenshot(named: "I see it")
        try open("sight", in: app, waitingFor: shutter)
        tap(app.buttons["Close"], "Close")
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 5))
    }

    @MainActor
    func testLandscape() {
        let app = launchDemo()
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        attachScreenshot(named: "Radar in landscape", after: 3)
        for name in ["Look up", "Map"] { XCTAssertTrue(isOnScreen(app.buttons[name]), name) }
        app.buttons["Map"].tap()
        attachScreenshot(named: "Map in landscape", after: 3)
        for name in ["My location", "Radar", "Filter", "Playback", "Settings"] {
            XCTAssertTrue(isOnScreen(app.buttons[name]), name)
        }
    }
}
