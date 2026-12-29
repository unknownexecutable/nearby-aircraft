import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

@Suite("Encoded polyline")
struct EncodedPolylineTests {
    @Test("decodes the example from Google's documentation")
    func decodesExample() {
        let line = EncodedPolyline.decode("_p~iF~ps|U_ulLnnqC_mqNvxq`@", decimals: 5)
        #expect(line.map(\.latitude) == [38.5, 40.7, 43.252])
        #expect(line.map(\.longitude) == [-120.2, -120.95, -126.453])
    }

    @Test("returns the points before the first invalid character")
    func keepsValidPart() {
        #expect(EncodedPolyline.decode("", decimals: 3).isEmpty)
        #expect(EncodedPolyline.decode("~~~~~~~~~~~~~~~~~~~~~~~~~", decimals: 3).isEmpty)
        #expect(EncodedPolyline.decode("_p~iF~ps|U_ulLnnqC\u{1F680}", decimals: 5).count == 2)
    }

    @Test("never returns a point that is not on the globe")
    func survivesRandomText() {
        var random = SeededGenerator(seed: 3)
        for _ in 0..<2000 {
            let text = String(decoding: [UInt8].random(maximumCount: 60, using: &random), as: UTF8.self)
            for point in EncodedPolyline.decode(text, decimals: .random(in: 0...9, using: &random)) {
                #expect(abs(point.latitude) <= 90)
                #expect(abs(point.longitude) <= 180)
            }
        }
    }
}
