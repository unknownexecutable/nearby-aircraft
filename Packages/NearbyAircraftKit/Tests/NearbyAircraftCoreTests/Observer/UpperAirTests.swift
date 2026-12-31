import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

/// Air whose temperature differs from the standard atmosphere, with a wind that is the same at all altitudes.
private struct TestAtmosphere {
    var center = Coordinate.sanFrancisco
    /// In kelvins.
    var warmth = -6.0
    var windDirection: Degrees = 250
    var windSpeed: Knots = 100

    /// Returns the difference between the two altitudes that aircraft send there.
    func difference(at position: LocalPoint, _ altitude: Feet) -> Feet {
        // The height of a pressure level grows with the temperature of all the air below it.
        let column = stride(from: 0, to: altitude, by: 100).reduce(0.0) {
            $0 + 100 * warmth / max(216.65, 288.15 - 0.0019812 * $1)
        }
        // The wind balances the slope of the level, which is higher on the right side of the wind on the northern half.
        let slope =
            2 * 7.2921e-5 * sin(center.latitude * radiansPerDegree) * (windSpeed * 1852 / 3600) / 9.80665 * 1852
            / 0.3048
        let side = (windDirection + 180 + 90) * radiansPerDegree
        return 400 + column + slope * (position.x * sin(side) + position.y * cos(side))
    }

    func reports(count: Int, altitudes: [Feet], seed: UInt64 = 1, along line: Degrees? = nil) -> [PositionReport] {
        var random = SeededGenerator(seed: seed)
        let projection = LocalProjection(center: center)
        return (0..<count).map { index in
            let distance = 190 * Double.random(in: 0...1, using: &random).squareRoot()
            let direction = (line ?? .random(in: 0..<360, using: &random)) * radiansPerDegree
            let position = LocalPoint(x: distance * sin(direction), y: distance * cos(direction))
            let altitude = altitudes[index % altitudes.count]
            return .test(AircraftAddress(rawValue: UInt32(index + 1)), at: projection.coordinate(of: position)) {
                $0.source = .adsb
                $0.altitude = .feet(altitude)
                let error = Double.random(in: -60...60, using: &random)
                $0.geometricAltitude =
                    altitude + difference(at: position, altitude) + (index.isMultiple(of: 15) ? 900 : error)
            }
        }
    }
}

@Suite("Upper air")
struct UpperAirTests {
    private static let flightLevels: [Feet] = [
        24_000, 26_000, 28_000, 30_000, 31_000, 32_000, 33_000, 34_000, 35_000, 36_000, 37_000, 38_000, 39_000, 41_000,
    ]

    @Test("measures the temperature and the wind although some aircraft are wrong", arguments: [-10.0, 0, 8])
    func measures(warmth: Double) throws {
        let atmosphere = TestAtmosphere(warmth: warmth)
        let air = try #require(
            UpperAir(from: atmosphere.reports(count: 120, altitudes: Self.flightLevels), around: atmosphere.center)
        )
        #expect(air.aircraftCount == 120)
        #expect(air.isKnown(at: atmosphere.center))
        let (latitude, longitude) = (atmosphere.center.latitude, atmosphere.center.longitude)
        #expect(!air.isKnown(at: Coordinate(clampingLatitude: latitude + 3, longitude: longitude)))
        for altitude in stride(from: UpperAir.altitudes.lowerBound, through: UpperAir.altitudes.upperBound, by: 4000) {
            let expected = StandardAtmosphere.temperature(at: altitude) - 273.15 + warmth
            #expect(abs(air.temperature(at: altitude) - expected) < 1.5, "at \(altitude) feet")
            let wind = try #require(air.wind(at: altitude))
            #expect(abs(wind.speed - 100) < 8, "at \(altitude) feet")
            #expect(abs(signedDegrees(wind.direction - 250)) < 5, "at \(altitude) feet")
            #expect(!wind.isMeasured)
        }
    }

    @Test("prefers the wind that at least three aircraft have measured, even if one of them is wrong")
    func prefersMeasuredWind() throws {
        let atmosphere = TestAtmosphere()
        var reports = atmosphere.reports(count: 120, altitudes: Self.flightLevels)
        let witnesses = reports.indices.filter {
            reports[$0].altitude == .feet(34_000) && atmosphere.center.distance(to: reports[$0].position) < 100
        }
        try #require(witnesses.count >= 3)
        for (index, wind) in zip(witnesses, [(300.0, 60.0), (90, 200), (310, 62)]) { reports[index].wind = wind }
        let air = try #require(UpperAir(from: reports, around: atmosphere.center))
        let wind = try #require(air.wind(at: 34_500))
        #expect(wind.isMeasured)
        #expect(abs(signedDegrees(wind.direction - 303)) < 5)
        #expect(abs(wind.speed - 58) < 5)
        #expect(try #require(air.wind(at: 30_000)).isMeasured == false, "Nobody has measured it at this altitude.")

        reports[witnesses[0]].wind = nil
        let other = try #require(UpperAir(from: reports, around: atmosphere.center))
        #expect(try #require(other.wind(at: 34_500)).isMeasured == false)
    }

    @Test("counts the latest measurement of each aircraft only")
    func countsAircraftOnce() throws {
        let atmosphere = TestAtmosphere()
        var reports = atmosphere.reports(count: 120, altitudes: Self.flightLevels)
        var witness = PositionReport.test(at: atmosphere.center, after: -60) {
            ($0.altitude, $0.wind) = (.feet(34_000), (180, 30))
        }
        for _ in 0..<5 {
            witness.timestamp = witness.timestamp + 10
            reports.append(witness)
        }
        let air = try #require(UpperAir(from: reports, around: atmosphere.center))
        #expect(try #require(air.wind(at: 34_000)).isMeasured == false)
    }

    @Test("knows that the wind turns the other way south of the equator, and is unpredictable near it")
    func considersRotation() throws {
        let wind = try #require(try self.wind(atLatitude: -33))
        #expect(abs(wind.speed - 100) < 8)
        #expect(abs(signedDegrees(wind.direction - 250)) < 5)
        #expect(try self.wind(atLatitude: 5) == nil)
    }

    private func wind(atLatitude latitude: Degrees) throws -> UpperAir.Wind? {
        var atmosphere = TestAtmosphere()
        atmosphere.center = Coordinate(clampingLatitude: latitude, longitude: 150)
        let reports = atmosphere.reports(count: 150, altitudes: Self.flightLevels)
        return try #require(UpperAir(from: reports, around: atmosphere.center)).wind(at: 34_000)
    }

    @Test("is unknown if the aircraft do not reveal it")
    func needsAircraft() throws {
        let atmosphere = TestAtmosphere()
        func air(_ reports: [PositionReport]) -> UpperAir? { UpperAir(from: reports, around: atmosphere.center) }
        #expect(air(atmosphere.reports(count: 39, altitudes: Self.flightLevels)) == nil)
        #expect(air(atmosphere.reports(count: 200, altitudes: [35_000, 36_000])) == nil)
        // On a single line, the slope to the sides is not known.
        let line = try #require(air(atmosphere.reports(count: 200, altitudes: Self.flightLevels, along: 30)))
        #expect(line.wind(at: 34_000) == nil)
        #expect(abs(line.temperature(at: 34_000) - (-52.2 - 6)) < 1.5)
        // The position of these aircraft has been calculated from the arrival of their signals.
        var reports = atmosphere.reports(count: 120, altitudes: Self.flightLevels)
        for index in reports.indices { reports[index].source = .mlat }
        #expect(air(reports) == nil)
    }
}

@Suite("Contrails")
struct ContrailTests {
    @Test(
        "form where the mixture of the exhaust and the air is saturated for a moment",
        arguments: [28_000.0, 35_000, 40_000]
    )
    func findsLimits(altitude: Feet) {
        let limits = Contrail.limits(at: altitude)
        // While the exhaust cools down, its vapor pressure and its temperature are on a straight line. In saturated air, this
        // line only touches the curve of saturation.
        func pressure(_ temperature: Double) -> Double { Contrail.saturationPressure(at: temperature) }
        let steepness = pressure(limits.saturated + 0.01) - pressure(limits.saturated - 0.01)
        let slope = steepness / 0.02
        let expected = 1.25 * 1004 * StandardAtmosphere.pressure(at: altitude) / (0.622 * 43.2e6 * 0.7)
        #expect(abs(slope / expected - 1) < 0.03)
        // From dry air, the same line begins without any vapor.
        #expect(abs((limits.saturated - limits.dry) * expected - pressure(limits.saturated)) < 0.01)
        #expect(limits.dry < limits.saturated - 5)
    }

    @Test("depend on the temperature and the altitude")
    func dependOnTemperature() {
        #expect(Contrail(at: 35_000, temperature: -60) == .certain)
        #expect(Contrail(at: 35_000, temperature: -47) == .possible)
        #expect(Contrail(at: 35_000, temperature: -38) == .impossible)
        // The thinner the air, the colder it has to be.
        #expect(Contrail(at: 26_000, temperature: -48) == .certain)
        #expect(Contrail(at: 41_000, temperature: -48) == .possible)
    }

    @Test("know the standard atmosphere")
    func knowsStandardAtmosphere() {
        #expect(abs(StandardAtmosphere.pressure(at: 18_000) - 50_600) < 50)
        #expect(abs(StandardAtmosphere.pressure(at: 36_000) - 22_730) < 50)
        #expect(abs(StandardAtmosphere.pressure(at: 45_000) - 14_750) < 50)
        #expect(abs(StandardAtmosphere.temperature(at: 30_000) - 228.7) < 0.1)
    }
}
