import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

@Suite("Space station")
struct SpaceStationTests {
    private struct Reference: Decodable {
        struct OrbitalElements: Decodable {
            /// In seconds since 1970, like all dates.
            let epoch: Double
            let meanMotion: Double
            let meanMotionDerivative: Double
            let eccentricity: Double
            let inclination: Degrees
            let ascendingNode: Degrees
            let argumentOfPerigee: Degrees
            let meanAnomaly: Degrees
        }

        struct Position: Decodable {
            let meanAnomaly: Degrees
            let ascendingNode: Degrees
            let location: Coordinate
            let date: Double
            let elevation: Degrees
            let azimuth: Degrees
            let isIlluminated: Bool
        }

        struct Pass: Decodable {
            let location: Coordinate
            let start: Double
            /// The date, the azimuth and the elevation. Empty if there is no visible pass.
            let points: [[Double]]
        }

        let orbit: OrbitalElements
        let positions: [Position]
        let passes: [Pass]
    }

    private let reference: Reference
    private let orbit: Orbit

    init() throws {
        reference = try TestFiles.reference("space-station")
        let elements = reference.orbit
        orbit = Orbit(
            epoch: Date(timeIntervalSince1970: elements.epoch),
            meanMotion: elements.meanMotion,
            meanMotionDerivative: elements.meanMotionDerivative,
            eccentricity: elements.eccentricity,
            inclination: elements.inclination,
            ascendingNode: elements.ascendingNode,
            argumentOfPerigee: elements.argumentOfPerigee,
            meanAnomaly: elements.meanAnomaly
        )
    }

    @Test("has an orbit in the format of CelesTrak")
    func decodes() throws {
        let decoded = try #require(JSONDecoder().decode([Orbit].self, from: TestFiles.data("Fixtures/iss.json")).first)
        #expect(abs(decoded.epoch.timeIntervalSince(orbit.epoch)) < 0.01)
        #expect(decoded.meanMotion == orbit.meanMotion)
        #expect(decoded.meanAnomaly == orbit.meanAnomaly)
    }

    @Test("does not accept the elements of another orbit")
    func rejectsImpossibleElements() throws {
        let json = String(decoding: try TestFiles.data("Fixtures/iss.json"), as: UTF8.self)
        let other = json.replacing(/"MEAN_MOTION":\s*[0-9.]+/, with: #""MEAN_MOTION":1.0027"#)
        #expect(other != json)
        #expect(throws: DecodingError.self) { try JSONDecoder().decode([Orbit].self, from: Data(other.utf8)) }
    }

    @Test("is where the reference data expects it")
    func matchesReference() {
        var difference = LargestDifference()
        for (index, expected) in reference.positions.enumerated() {
            var orbit = orbit
            orbit.meanAnomaly = expected.meanAnomaly
            orbit.ascendingNode = expected.ascendingNode
            let position = orbit.observedPosition(
                from: expected.location,
                at: Date(timeIntervalSince1970: expected.date)
            )
            difference.add(position.elevation, expected.elevation, "case \(index)")
            difference.add(signedDegrees(position.azimuth - expected.azimuth), 0, "case \(index)")
            #expect(position.isVisible == (expected.isIlluminated && expected.elevation > 0), "case \(index)")
        }
        #expect(difference.value < 1e-4, "degrees: \(difference)")
    }

    @Test("is found while it passes, and afterwards its next pass is")
    func findsCurrentPass() throws {
        func nextPass(after date: Date) throws -> SpaceStationPass {
            try #require(orbit.nextVisiblePass(over: .sanFrancisco, after: date))
        }
        let pass = try nextPass(after: orbit.epoch)
        #expect(try nextPass(after: pass.peak.date).start.date.timeIntervalSince(pass.start.date).magnitude < 20)
        #expect(try nextPass(after: pass.end.date + 1).start.date > pass.end.date + 600)
    }

    @Test("passes at the times of the reference data")
    func findsPasses() {
        for (index, expected) in reference.passes.enumerated() {
            let start = Date(timeIntervalSince1970: expected.start)
            let points = orbit.nextVisiblePass(over: expected.location, after: start)?.points ?? []
            #expect(points.count == expected.points.count, "case \(index)")
            for (point, expectedPoint) in zip(points, expected.points) {
                #expect(abs(point.date.timeIntervalSince1970 - expectedPoint[0]) < 0.001)
                #expect(abs(signedDegrees(point.azimuth - expectedPoint[1])) <= 0.51)
                #expect(abs(point.elevation - expectedPoint[2]) <= 1)
            }
        }
    }

    @Test("has a way that begins and ends near the horizon, also where it leads through the shadow of the Earth")
    func findsHiddenWay() throws {
        var shadowCount = 0
        for (index, expected) in reference.passes.enumerated() {
            let start = Date(timeIntervalSince1970: expected.start)
            guard let pass = orbit.nextVisiblePass(over: expected.location, after: start) else { continue }
            let way = pass.hiddenStart + pass.points + pass.hiddenEnd
            #expect(way[0].elevation < 13, "case \(index)")
            #expect(way[way.count - 1].elevation < 13, "case \(index)")
            #expect(zip(way, way.dropFirst()).allSatisfy { abs($1.date.timeIntervalSince($0.date) - 20) < 0.001 })
            // It takes more than half an hour through the shadow, and only a few minutes across the sky.
            #expect(!pass.comesOutOfShadow || !pass.entersShadow, "case \(index)")
            #expect(!pass.comesOutOfShadow || !pass.hiddenStart.isEmpty, "case \(index)")
            #expect(!pass.entersShadow || !pass.hiddenEnd.isEmpty, "case \(index)")
            if pass.comesOutOfShadow || pass.entersShadow { shadowCount += 1 }
        }
        #expect(shadowCount > 0)
    }
}
