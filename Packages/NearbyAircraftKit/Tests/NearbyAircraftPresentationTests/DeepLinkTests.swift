import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

@Suite("Deep links")
struct DeepLinkTests {
    @Test("lead to the same place after they have been a URL")
    func areURLs() {
        let links: [DeepLink] = [
            .radar, .nearby, .alerts, .dayPicture, .sounds, .photos, .spaceStation, .sight(nil), .sight(.test),
            .aircraft(.test), .card("B744"),
        ]
        for link in links { #expect(DeepLink(link.url) == link) }
        #expect(DeepLink.aircraft(.test).url.absoluteString == "nearbyaircraft://aircraft/a00001")
        #expect(DeepLink.sight(nil).url.absoluteString == "nearbyaircraft://sight")
    }

    @Test(
        "are ignored if they are not valid",
        arguments: [
            "https://aircraft/a00001", "nearbyaircraft://aircraft", "nearbyaircraft://aircraft/xyz",
            "nearbyaircraft://somewhere", "nearbyaircraft:", "nearbyaircraft://nearby/a00001",
            "nearbyaircraft://sight/xyz", "nearbyaircraft://card", "nearbyaircraft://card/NONE",
        ]
    )
    func rejectsInvalidURLs(text: String) throws {
        #expect(DeepLink(try #require(URL(string: text))) == nil)
    }
}
