import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

@Suite("Deep links")
struct DeepLinkTests {
    @Test("lead to the same place after they have been a URL")
    func areURLs() {
        let links: [DeepLink] = [.nearby, .alerts, .aircraft(.test)]
        for link in links { #expect(DeepLink(link.url) == link) }
        #expect(DeepLink.aircraft(.test).url.absoluteString == "nearbyaircraft://aircraft/a00001")
    }

    @Test(
        "are ignored if they are not valid",
        arguments: [
            "https://aircraft/a00001", "nearbyaircraft://aircraft", "nearbyaircraft://aircraft/xyz",
            "nearbyaircraft://somewhere", "nearbyaircraft:", "nearbyaircraft://nearby/a00001",
        ]
    )
    func rejectsInvalidURLs(text: String) throws {
        #expect(DeepLink(try #require(URL(string: text))) == nil)
    }
}
