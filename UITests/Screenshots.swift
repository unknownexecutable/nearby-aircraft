import XCTest

extension XCTestCase {
    /// Keeps a picture of the screen with the results of the tests.
    ///
    /// - Parameter duration: How long the page needs until it has loaded everything.
    @MainActor
    func attachScreenshot(named name: String, after duration: TimeInterval = 1) {
        Thread.sleep(forTimeInterval: duration)
        let picture = XCUIScreen.main.screenshot().pngRepresentation
        let attachment = XCTAttachment(data: picture, uniformTypeIdentifier: "public.png")
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
