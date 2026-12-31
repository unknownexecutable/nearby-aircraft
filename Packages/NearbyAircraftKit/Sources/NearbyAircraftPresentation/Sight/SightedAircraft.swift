import Foundation
import NearbyAircraftCore

/// An aircraft as the user sees it in the sky.
struct SightedAircraft {
    let track: Track
    let altitude: Altitude
    let position: SkyPosition
    let direction: SIMD3<Double>
    let pose: AircraftModel.Pose

    /// - Parameter time: The aircraft has to be in the air then.
    init?(_ flight: Flight, at time: Timestamp, observerAltitude: Feet) {
        guard let point = flight.trajectory.point(at: time), let feet = point.altitude.feet else { return nil }
        let position = SkyPosition(of: point, observerAltitude: observerAltitude)
        guard position.elevation > 0.5 else { return nil }
        track = flight.track
        altitude = point.altitude
        self.position = position
        direction = SIMD3(azimuth: position.azimuth, elevation: position.elevation)
        let later = flight.trajectory.point(at: time + 2) ?? point
        // Knots are 101 feet per minute.
        let climb = ((later.altitude.feet ?? feet) - feet) * 30
        let turnRate = signedDegrees(later.heading - point.heading) / 2
        pose = AircraftModel.Pose(
            heading: point.heading,
            climbAngle: atan2(climb, 101 * max(40, point.groundSpeed)) / radiansPerDegree,
            // In a coordinated turn.
            bankAngle: atan(turnRate * point.groundSpeed / 1091) / radiansPerDegree
        )
    }

    /// Close aircraft are drawn larger than those far away, but all of them much larger than they are.
    var drawnSize: Double { (46 * pow(5 / max(1, position.slantRange), 0.4)).clamped(to: 22...64) }

    /// Returns where the aircraft will be in the sky within the next minute.
    static func course(of flight: Flight, from time: Timestamp, observerAltitude: Feet) -> [SIMD3<Double>] {
        stride(from: 0, through: 60, by: 4).compactMap { delay in
            flight.trajectory.point(at: time + delay).map { point in
                let position = SkyPosition(of: point, observerAltitude: observerAltitude)
                return SIMD3(azimuth: position.azimuth, elevation: position.elevation)
            }
        }
    }
}
