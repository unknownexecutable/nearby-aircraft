import Foundation

package struct TrajectoryPoint: Sendable, Hashable {
    package var position: LocalPoint
    /// Not wrapped at 360 degrees, so that it can be interpolated.
    package var heading: Degrees
    package var groundSpeed: Knots
    package var altitude: Altitude
}

extension TrajectoryPoint {
    init(_ state: MotionState) {
        self.init(
            position: state.position,
            heading: state.heading ?? 0,
            groundSpeed: state.groundSpeed,
            altitude: state.altitude
        )
    }
}

extension TrajectoryIntegrator {
    fileprivate var point: TrajectoryPoint {
        TrajectoryPoint(
            position: position,
            heading: heading,
            groundSpeed: groundSpeed,
            altitude: hasAltitude ? .feet(altitude) : .unknown
        )
    }
}

/// A moment at which an aircraft is close enough to the center to be seen high in the sky.
package struct OverheadPass: Sendable, Hashable {
    package let time: Timestamp
    package let position: LocalPoint
}

/// The predicted path of an aircraft, with a point every two seconds.
package struct Trajectory: Sendable {
    static let stepDuration: Seconds = 2
    static let defaultDuration: Seconds = 480

    package private(set) var start: Timestamp
    /// An aircraft that does not move has a single point.
    package private(set) var points: [TrajectoryPoint]
    package let landing: (time: Timestamp, runway: Runway)?

    init(
        from state: MotionState,
        at start: Timestamp,
        runways: [Runway],
        duration: Seconds = Self.defaultDuration
    ) {
        var integrator = TrajectoryIntegrator(state, runways: runways)
        var points = [TrajectoryPoint(state)]
        if integrator.isMoving {
            let stepCount = Int(duration / Self.stepDuration)
            points.reserveCapacity(stepCount + 1)
            while points.count <= stepCount, integrator.advance() { points.append(integrator.point) }
        }
        landing =
            integrator.hasLanded
            ? integrator.runway.map { (start + Double(points.count) * Self.stepDuration, $0) } : nil
        self.start = start
        self.points = points
    }

    /// Returns the part after a point in time, or `nil` if the aircraft has landed by then.
    func suffix(from time: Timestamp) -> Trajectory? {
        if let landing, landing.time <= time { return nil }
        guard time > start else { return self }
        var copy = self
        copy.start = time
        let steps = stride(from: (time - start) / Self.stepDuration, to: Double(points.count - 1), by: 1)
        copy.points = steps.map(point(atStep:)) + [end]
        return copy
    }

    /// Before the start and after the end, the aircraft stands still.
    ///
    /// - Returns: `nil` if the aircraft has landed.
    package func point(at time: Timestamp) -> TrajectoryPoint? {
        if let landing, time >= landing.time { return nil }
        return point(atStep: (time - start) / Self.stepDuration)
    }

    /// The threshold of the runway, or the last point that can be predicted.
    package var end: TrajectoryPoint { points[points.count - 1] }

    private func point(atStep step: Double) -> TrajectoryPoint {
        guard points.count > 1 else { return points[0] }
        let step = step.clamped(to: 0...Double(points.count - 1))
        let index = min(points.count - 2, Int(step))
        let fraction = step - Double(index)
        let a = points[index]
        let b = points[index + 1]
        return TrajectoryPoint(
            position: LocalPoint(
                x: a.position.x + (b.position.x - a.position.x) * fraction,
                y: a.position.y + (b.position.y - a.position.y) * fraction
            ),
            heading: a.heading + (b.heading - a.heading) * fraction,
            groundSpeed: a.groundSpeed + (b.groundSpeed - a.groundSpeed) * fraction,
            altitude: Self.interpolated(a.altitude, b.altitude, fraction)
        )
    }

    private static func interpolated(_ a: Altitude, _ b: Altitude, _ fraction: Double) -> Altitude {
        guard let from = a.feet, let to = b.feet else { return a }
        return .feet(from + (to - from) * fraction)
    }

    /// Lets the trajectory start where the aircraft is drawn at the moment.
    ///
    /// Every report corrects the position a little. Instead of jumping there, the aircraft joins the corrected course within 8 to
    /// 18 seconds. It jumps only if it is too far away.
    func blended(from displayed: DisplayedPosition) -> Trajectory {
        let gap = displayed.position.distance(to: points[0].position)
        guard points.count >= CorrectionBlend.minimumPointCount, gap <= CorrectionBlend.maximumGap else { return self }
        var copy = self
        // The displayed heading can be beyond 360 degrees after a turn. The new one continues from there, or the aircraft
        // would spin around once.
        let turns = ((displayed.heading - points[0].heading) / 360).rounded() * 360
        for index in points.indices { copy.points[index].heading += turns }
        CorrectionBlend.apply(to: &copy.points, from: displayed)
        return copy
    }

    /// Converts the trajectory to another projection.
    func mapPositions(_ convert: (LocalPoint) -> LocalPoint) -> Trajectory {
        var copy = self
        for index in points.indices { copy.points[index].position = convert(points[index].position) }
        return copy
    }

    /// When the aircraft is at least 30 degrees above the horizon as seen from the center, or very close.
    ///
    /// - Parameter observerAltitude: Above sea level, like the altitude of the aircraft.
    func overheadPasses(observerAltitude: Feet) -> [OverheadPass] {
        guard points.count > 2 else { return [] }
        func squaredDistance(_ index: Int) -> Double {
            let position = points[index].position
            return position.x * position.x + position.y * position.y
        }
        var passes: [OverheadPass] = []
        var before = squaredDistance(0)
        var current = squaredDistance(1)
        for index in 1..<(points.count - 1) {
            let after = squaredDistance(index + 1)
            if current <= before, current < after {
                // The minimum of the parabola through the three points.
                let step = Double(index) + (before - after) / 2 / (before - 2 * current + after)
                let closest = point(atStep: step)
                // An aircraft that is lower than this is landing or taking off.
                if let altitude = closest.altitude.feet, altitude > observerAltitude + 300, closest.groundSpeed > 50,
                    closest.position.distance
                        < min(6, max(1.2, 1.7 * (altitude - observerAltitude) / feetPerNauticalMile))
                {
                    passes.append(OverheadPass(time: start + step * Self.stepDuration, position: closest.position))
                }
            }
            (before, current) = (current, after)
        }
        return passes
    }

    /// The smallest distance to the center.
    func closestDistance(within duration: Seconds) -> NauticalMiles {
        let last = min(points.count - 1, Int(duration / Self.stepDuration))
        return points[0...last].reduce(.infinity) { min($0, $1.position.distance) }
    }
}
