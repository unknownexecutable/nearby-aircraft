import Foundation
import NearbyAircraftCore

/// A model of an aircraft made of two flat plates, one with the wings and one with the fin. It looks right from every side.
struct AircraftModel {
    /// How the aircraft lies in the air. The vectors point east, north and up.
    struct Pose {
        let forward: SIMD3<Double>
        let right: SIMD3<Double>
        let up: SIMD3<Double>

        /// - Parameters:
        ///   - climbAngle: Positive if the aircraft climbs.
        ///   - bankAngle: Positive if the right wing is down.
        init(heading: Degrees, climbAngle: Degrees, bankAngle: Degrees) {
            forward = SIMD3(azimuth: heading, elevation: climbAngle)
            let level = SIMD3(azimuth: heading + 90, elevation: 0)
            let top = level.cross(forward)
            let (sine, cosine) = (sin(bankAngle * radiansPerDegree), cos(bankAngle * radiansPerDegree))
            right = level * cosine - top * sine
            up = top * cosine + level * sine
        }
    }

    /// From above, with the nose up.
    private let planform: [LineDrawing.Element]
    /// From the side, with the nose on the left.
    private let side: [LineDrawing.Element]

    private static let fuselageAndFin = StrokeFont.elements(
        ofPath:
            "M-.5 .01C-.47 -.035 -.41 -.05 -.34 -.05L.29 -.05L.4 -.2L.49 -.2L.455 -.035L.5 -.015C.42 .02 .3 .045 .1 .05"
            + "L-.37 .05C-.45 .045 -.49 .03 -.5 .01Z"
    )
    private static let cabinAndBoom = StrokeFont.elements(
        ofPath:
            "M-.42 .03C-.4 -.07 -.32 -.13 -.2 -.13C-.1 -.13 -.02 -.09 .03 -.05L.42 -.03L.47 -.13L.52 -.13L.49 .02L.03 .04"
            + "C-.05 .1 -.15 .12 -.25 .12C-.35 .12 -.42 .09 -.42 .03Z"
    )

    init(of track: Track) {
        let type = Atlas.bundled.aircraftType(track.type)
        planform = type.map { Silhouette(of: $0).elements } ?? Planform(track.airframe).outlines
        side = track.airframe == .helicopter ? Self.cabinAndBoom : Self.fuselageAndFin
    }

    /// Returns the outlines of both plates on the screen, or an empty array if the aircraft is not in front of the user.
    ///
    /// - Parameters:
    ///   - direction: Where the aircraft is.
    ///   - size: Its length on the screen if it was seen exactly from above.
    func outlines(
        in projection: SightProjection,
        toward direction: SIMD3<Double>,
        _ pose: Pose,
        size: Double
    ) -> [[LineDrawing.Element]] {
        guard projection.point(toward: direction) != nil else { return [] }
        let scale = size / projection.focalLength
        func outline(
            _ elements: [LineDrawing.Element],
            _ horizontal: SIMD3<Double>,
            _ vertical: SIMD3<Double>
        )
            -> [LineDrawing.Element]
        {
            elements.map { element in
                element.mapPoints { point in
                    let offset = horizontal * (point.x * scale) + vertical * (point.y * scale)
                    // The aircraft is small and in front of the user, so all of its points are.
                    return projection.point(toward: direction + offset) ?? .zero
                }
            }
        }
        return [outline(planform, pose.right, -pose.forward), outline(side, -pose.forward, -pose.up)]
    }
}
