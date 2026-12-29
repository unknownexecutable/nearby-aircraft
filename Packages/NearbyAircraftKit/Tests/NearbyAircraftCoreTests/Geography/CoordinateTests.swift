import Testing

@testable import NearbyAircraftCore

@Suite("Coordinate")
struct CoordinateTests {
    @Test("is always on the globe")
    func validatesRange() {
        #expect(Coordinate(latitude: 91, longitude: 0) == nil)
        #expect(Coordinate(latitude: 0, longitude: -181) == nil)
        #expect(Coordinate(latitude: .nan, longitude: 0) == nil)
        #expect(Coordinate(clampingLatitude: 95, longitude: 190) == Coordinate(latitude: 90, longitude: -170))
    }

    @Test("computes distances along great circles")
    func computesDistances() throws {
        let sfo = try #require(Coordinate(latitude: 37.6189, longitude: -122.375))
        let jfk = try #require(Coordinate(latitude: 40.6398, longitude: -73.7789))
        let origin = try #require(Coordinate(latitude: 0, longitude: 0))
        let antipode = try #require(Coordinate(latitude: 0, longitude: 180))
        #expect(abs(sfo.distance(to: jfk) - 2239) < 5)
        #expect(sfo.distance(to: sfo) == 0)
        #expect(abs(origin.distance(to: antipode) - 10_800) < 0.001)
    }

    @Test("computes the initial bearing of a great circle")
    func computesBearings() throws {
        let sfo = try #require(Coordinate(latitude: 37.6189, longitude: -122.375))
        let jfk = try #require(Coordinate(latitude: 40.6398, longitude: -73.7789))
        #expect(abs(sfo.bearing(to: jfk) - 70) < 1)
    }
}

@Suite("Coarse coordinate")
struct CoarseCoordinateTests {
    @Test("contains no more than two decimals of a location")
    func roundsLocation() throws {
        let coarse = CoarseCoordinate(try #require(Coordinate(latitude: 37.774929, longitude: -122.419416)))
        #expect(coarse.coordinate == Coordinate(latitude: 37.77, longitude: -122.42))
    }
}

@Suite("Compass")
struct CompassTests {
    @Test(
        "abbreviates directions",
        arguments: [(-0.1, "N"), (359.9, "N"), (22, "N"), (23, "NE"), (70, "E"), (200, "S"), (-90, "W")]
    )
    func abbreviates(degrees: Degrees, abbreviation: String) {
        #expect(Compass.abbreviation(for: degrees) == abbreviation)
    }
}

@Suite("Angles")
struct AngleTests {
    @Test("are wrapped into their range")
    func wraps() {
        #expect(signedDegrees(190) == -170)
        #expect(signedDegrees(180) == -180)
        #expect(signedDegrees(-725) == -5)
        #expect(compassDegrees(-90) == 270)
        #expect(compassDegrees(720) == 0)
        #expect(compassDegrees(-1e-300) == 0, "Adding 360 to a tiny negative number yields 360, which is out of range.")
    }
}
