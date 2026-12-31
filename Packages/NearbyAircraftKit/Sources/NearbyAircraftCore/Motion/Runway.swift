import Foundation

/// One end of a runway, in a ``LocalProjection``. A runway that is used in both directions is two values.
package struct Runway: Sendable, Hashable {
    /// Where the landing begins.
    package let threshold: LocalPoint
    package let heading: Degrees
    /// Of the whole runway.
    package let length: NauticalMiles
    /// From the end of the runway to the threshold. Before it, aircraft can only take off.
    package let displacement: NauticalMiles
    let elevation: Feet
    /// 0 for the largest airport in the area.
    let airportRank: Int
    /// Whether airlines fly to the airport.
    let hasScheduledService: Bool
    /// The airport and the number, such as `SFO 28R`.
    package let name: String

    // The unit vector of the heading. It is needed for every aircraft in every step.
    private let directionX: Double
    private let directionY: Double

    init(
        threshold: LocalPoint,
        heading: Degrees,
        length: NauticalMiles,
        displacement: NauticalMiles = 0,
        elevation: Feet,
        airportRank: Int,
        hasScheduledService: Bool,
        name: String
    ) {
        self.threshold = threshold
        self.heading = heading
        self.length = length
        self.displacement = displacement
        self.elevation = elevation
        self.airportRank = airportRank
        self.hasScheduledService = hasScheduledService
        self.name = name
        directionX = sin(heading * radiansPerDegree)
        directionY = cos(heading * radiansPerDegree)
    }

    /// Where the runway begins and where it ends.
    package var ends: (LocalPoint, LocalPoint) {
        func point(_ distance: NauticalMiles) -> LocalPoint {
            LocalPoint(x: threshold.x + distance * directionX, y: threshold.y + distance * directionY)
        }
        return (point(-displacement), point(length - displacement))
    }

    /// Airliners almost never use an airport without scheduled flights, except for a few large ones for freight.
    func isSuitable(for airframe: Airframe) -> Bool {
        length >= airframe.minimumRunwayLength && (!airframe.isAirliner || hasScheduledService || length > 1.35)
    }

    struct RelativePosition: Sendable, Hashable {
        /// Along the heading of the runway. Negative beyond the threshold.
        var distanceToThreshold: NauticalMiles
        /// From the extended centerline, positive to its right.
        var lateralOffset: NauticalMiles
        var headingError: Degrees
    }

    /// Returns the point on the centerline of the runway that is closest to a position.
    func closestPoint(to position: LocalPoint) -> LocalPoint {
        let (dx, dy) = (position.x - threshold.x, position.y - threshold.y)
        let distance = (dx * directionX + dy * directionY).clamped(to: -displacement...(length - displacement))
        return LocalPoint(x: threshold.x + distance * directionX, y: threshold.y + distance * directionY)
    }

    func relativePosition(of position: LocalPoint, heading: Degrees) -> RelativePosition {
        let dx = position.x - threshold.x
        let dy = position.y - threshold.y
        return RelativePosition(
            distanceToThreshold: -(dx * directionX + dy * directionY),
            lateralOffset: dx * directionY - dy * directionX,
            headingError: signedDegrees(heading - self.heading)
        )
    }
}

/// The runways of an area, in a projection around its center.
package struct RunwaySet: Sendable {
    package let projection: LocalProjection
    package let runways: [Runway]
    /// An estimate for the center. It is needed for every aircraft in every frame.
    let groundElevation: Feet

    init(projection: LocalProjection, runways: [Runway]) {
        (self.projection, self.runways) = (projection, runways)
        groundElevation = Self.elevation(of: runways, near: LocalPoint(x: 0, y: 0))
    }

    /// Returns the elevation of the closest runway, as an estimate for that of the ground around it.
    func groundElevation(near position: LocalPoint) -> Feet { Self.elevation(of: runways, near: position) }

    private static func elevation(of runways: [Runway], near position: LocalPoint) -> Feet {
        runways.min { $0.threshold.distance(to: position) < $1.threshold.distance(to: position) }?.elevation ?? 0
    }
}
