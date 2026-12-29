import Foundation
import NearbyAircraftCore

extension SimulatedAircraft {
    package struct UnknownRunwayError: Error { let name: String }

    /// Returns an aircraft on final approach, 9 miles before a runway.
    ///
    /// - Parameter runwayName: The airport and the number, such as `DEN 16R`.
    package static func approaching(_ runwayName: String, callsign: ShortCode) throws -> SimulatedAircraft {
        var aircraft = try alignedWithRunway(runwayName, distance: -9, height: 2900)
        (aircraft.callsign, aircraft.groundSpeed, aircraft.verticalRate) = (callsign, 150, -750)
        return aircraft
    }

    /// Returns an aircraft that has taken off from a runway.
    ///
    /// - Parameter distance: From the start of the runway.
    package static func departing(
        _ runwayName: String,
        callsign: ShortCode,
        distance: NauticalMiles = 1.3
    ) throws -> SimulatedAircraft {
        var aircraft = try alignedWithRunway(runwayName, distance: distance, height: 60 + 230 * (distance - 1.3))
        (aircraft.callsign, aircraft.groundSpeed, aircraft.verticalRate) = (callsign, 160, 1800)
        return aircraft
    }

    /// - Parameter distance: From the start of the runway.
    private static func alignedWithRunway(
        _ name: String,
        distance: NauticalMiles,
        height: Feet
    ) throws -> SimulatedAircraft {
        guard let airport = Atlas.bundled.airport(ShortCode(String(name.prefix(3)))) else {
            throw UnknownRunwayError(name: name)
        }
        let runways = Atlas.bundled.runways(around: airport.coordinate, radius: 5)
        guard let runway = runways.runways.first(where: { $0.name == name }) else {
            throw UnknownRunwayError(name: name)
        }
        let course = runway.heading * .pi / 180
        let point = LocalPoint(
            x: runway.threshold.x + sin(course) * distance,
            y: runway.threshold.y + cos(course) * distance
        )
        return SimulatedAircraft(
            address: .test,
            callsign: .empty,
            start: runways.projection.coordinate(of: point),
            heading: runway.heading,
            groundSpeed: 0,
            altitude: airport.elevation + height
        )
    }
}
