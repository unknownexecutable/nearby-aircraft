import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

@Suite("Celestial crossing")
struct CelestialCrossingTests {
    /// Noon in California. The sun is 28 degrees above the horizon.
    private let clock = Simulation().environment.clock
    private var sun: CelestialPosition { CelestialBody.sun.position(from: .sanFrancisco, at: clock.date + 60) }

    /// Returns the scene with an airliner that crosses the sun after a minute, for somebody at a place.
    ///
    /// - Parameter place: Relative to the user, in feet.
    private func scene(
        crossingFor place: (x: Feet, y: Feet) = (0, 0),
        heading: Degrees = 90,
        altimeterError: Feet = 0,
        _ change: (inout PositionReport) -> Void = { _ in }
    ) -> SkyScene {
        let area = CoverageArea(center: .sanFrancisco, radius: 25)
        let elevation = Atlas.bundled.runways(around: area.center, radius: 45).groundElevation
        var distance = 0.0
        for _ in 0..<5 {
            // The ground curves away below the aircraft.
            let height = (35_000 - elevation + altimeterError) / feetPerNauticalMile - distance * distance / 6880
            distance = height / tan(sun.elevation * radiansPerDegree)
        }
        let (azimuth, direction) = (sun.azimuth * radiansPerDegree, heading * radiansPerDegree)
        // It flies 7.5 miles in a minute.
        let start = LocalPoint(
            x: place.x / feetPerNauticalMile + sin(azimuth) * distance - 7.5 * sin(direction),
            y: place.y / feetPerNauticalMile + cos(azimuth) * distance - 7.5 * cos(direction)
        )
        let position = LocalProjection(center: .sanFrancisco).coordinate(of: start)
        let report = PositionReport.test(at: position, after: clock.now.seconds) {
            ($0.type, $0.altitude, $0.groundSpeed, $0.heading) = ("A320", .feet(35_000), 450, heading)
            $0.geometricAltitude = 35_000 + altimeterError
            change(&$0)
        }
        return SkyScene(of: TrackSnapshot(of: [report]), in: area, at: clock.now)
    }

    private func crossings(in scene: SkyScene) -> [CelestialCrossing] {
        scene.celestialCrossings(after: clock.now, clock)
    }

    @Test("is found when the aircraft covers the sun for the user", arguments: [0, 90, 200, 330] as [Degrees])
    func findsCrossing(heading: Degrees) throws {
        let crossing = try #require(crossings(in: scene(heading: heading)).first)
        #expect(crossing.body == .sun)
        #expect(abs(crossing.time - clock.now - 60) < 1)
        #expect(abs(crossing.bodyPosition.elevation - sun.elevation) < 0.1)
    }

    @Test("is only seen within some hundred feet")
    func isLocal() {
        // At a slant range of 12 miles, the radius of the sun is 340 feet to the side. Towards the sun, the height of the sun
        // makes the distance look half as long.
        #expect(crossings(in: scene(crossingFor: (0, 250), heading: 0)).count == 1)
        #expect(crossings(in: scene(crossingFor: (250, 0), heading: 0)).count == 1)
        #expect(crossings(in: scene(crossingFor: (450, 0), heading: 0)).isEmpty)
        #expect(crossings(in: scene(crossingFor: (0, 450))).count == 1)
        #expect(crossings(in: scene(crossingFor: (0, 900))).isEmpty)
    }

    @Test("considers that the altimeter shows the wrong altitude in warm air")
    func correctsAltitude() {
        #expect(crossings(in: scene(altimeterError: 1500)).count == 1)
        #expect(crossings(in: scene(altimeterError: 1500) { $0.geometricAltitude = nil }).isEmpty)
    }

    @Test("is not predicted for aircraft that may still change their path, and not for the distant future")
    func ignoresUncertainPaths() {
        #expect(crossings(in: scene { $0.verticalRate = 1000 }).isEmpty)
        #expect(crossings(in: scene { $0.altitude = .feet(20_000) }).isEmpty)
        let scene = scene()
        #expect(scene.celestialCrossings(after: clock.now + 61, clock).isEmpty)
        #expect(scene.celestialCrossings(after: clock.now - 40, clock).isEmpty)
    }

    @Test("is not predicted for aircraft that are not received any more")
    func ignoresOldReports() {
        func crossingCount(age: Seconds) -> Int {
            let scene = scene {
                // The same path, reported earlier.
                let projection = LocalProjection(center: $0.position)
                $0.position = projection.coordinate(of: LocalPoint(x: -7.5 * age / 60, y: 0))
                $0.timestamp = clock.now - age
            }
            return crossings(in: scene).count
        }
        #expect(crossingCount(age: 40) == 1)
        #expect(crossingCount(age: 80) == 0)
    }

    @Test("needs a body that is well above the horizon")
    func requiresElevation() {
        let evening = Simulation(start: Date(timeIntervalSince1970: 1_798_315_200 + 4 * 3600)).environment.clock
        let position = CelestialBody.sun.position(from: .sanFrancisco, at: evening.date)
        #expect((0...12).contains(position.elevation))
        // This one flies away from the user in the direction of the sun, so it is in front of it at some point.
        let report = PositionReport.test(at: .sanFrancisco, after: evening.now.seconds) {
            ($0.type, $0.altitude, $0.groundSpeed, $0.heading) = ("A320", .feet(35_000), 450, position.azimuth)
        }
        let area = CoverageArea(center: .sanFrancisco, radius: 25)
        let scene = SkyScene(of: TrackSnapshot(of: [report]), in: area, at: evening.now)
        #expect(scene.celestialCrossings(after: evening.now, evening).isEmpty)
    }
}
