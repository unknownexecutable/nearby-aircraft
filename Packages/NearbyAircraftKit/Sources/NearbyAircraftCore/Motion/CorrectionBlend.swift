import Foundation

/// Moves an aircraft from where it is drawn onto its corrected trajectory.
///
/// The path is a cubic Hermite curve, so it has no visible kink at either end.
enum CorrectionBlend {
    static let minimumPointCount = 12
    static let maximumGap: NauticalMiles = 12

    /// 8 seconds for a small gap, up to 18 for a large one.
    static func stepCount(gap: NauticalMiles, groundSpeed: Knots, available: Int) -> Int {
        let duration = min(18, 8 + gap / (groundSpeed / 3600) / 6)
        return min(available, Int((duration / Trajectory.stepDuration).rounded()))
    }

    static func apply(to points: inout [TrajectoryPoint], from displayed: DisplayedPosition) {
        let start = points[0]
        let speed = start.groundSpeed / 3600
        guard speed > 0 else { return }
        let count = stepCount(
            gap: displayed.position.distance(to: start.position),
            groundSpeed: start.groundSpeed,
            available: points.count - 1
        )
        guard count > 0 else { return }
        let duration = Double(count) * Trajectory.stepDuration
        let end = points[count]
        // The tangents: the distance flown during the blend in the direction at either end.
        func tangent(_ heading: Degrees, _ speed: Double) -> (x: Double, y: Double) {
            let angle = heading * radiansPerDegree
            return (sin(angle) * speed * duration, cos(angle) * speed * duration)
        }
        let startTangent = tangent(displayed.heading, speed)
        let endTangent = tangent(end.heading, end.groundSpeed / 3600)
        let curveX = HermiteCurve(from: displayed.position.x, startTangent.x, to: end.position.x, endTangent.x)
        let curveY = HermiteCurve(from: displayed.position.y, startTangent.y, to: end.position.y, endTangent.y)

        for index in 0...count {
            let t = Double(index) / Double(count)
            let heading = points[index].heading
            let (dx, dy) = (curveX.slope(at: t), curveY.slope(at: t))
            // The nose follows the curve as far as the curve leads forward. If the aircraft has to fall back, it keeps its
            // heading instead of turning around.
            let angle = heading * radiansPerDegree
            let forward = (dx * sin(angle) + dy * cos(angle)) / (speed * duration)
            let deviation = signedDegrees(atan2(dx, dy) / radiansPerDegree - heading)
            points[index].position = LocalPoint(x: curveX.value(at: t), y: curveY.value(at: t))
            points[index].heading = heading + forward.clamped(to: 0...1) * deviation.clamped(to: -70...70)
        }
    }
}
