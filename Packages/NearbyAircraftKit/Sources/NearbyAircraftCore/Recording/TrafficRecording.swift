import Foundation

/// The recorded traffic of an area, which can be played forwards and backwards at any speed.
package struct TrafficRecording: Sendable {
    package struct Aircraft: Sendable, Identifiable {
        /// The aircraft at the end of the recording.
        package let track: Track
        fileprivate let points: [Point]

        package var id: AircraftAddress { track.address }
    }

    fileprivate struct Point: Sendable {
        let date: Date
        /// In the projection of the map.
        let position: LocalPoint
        /// The distance per second in the projection.
        let speed: Double
        let groundSpeed: Knots
        let heading: Degrees?
        let altitude: Altitude
    }

    /// Ends earlier than requested if there was too much traffic for the memory of the device.
    package let period: ClosedRange<Date>
    package let projection: MercatorProjection
    /// The most important ones first.
    package let aircraft: [Aircraft]
    /// Larger than the screen, so that the user can move the map.
    private let bounds: BoundingBox

    /// During a longer gap, the aircraft is not shown. It was out of range, or the app was not running.
    private static let maximumGap: Seconds = 150
    /// How long an aircraft remains visible after its last position.
    private static let lingerDuration: Seconds = 8

    /// Whether the recording contains everything that a map shows. If not, load another one.
    package func covers(_ viewport: MapViewport) -> Bool { bounds.contains(viewport.boundingBox) }

    /// Returns the aircraft that were received at a date, as many as on the live map, and like there the most important ones at
    /// the end.
    package func traffic(at date: Date, _ selection: TrafficSelection) -> [(track: Track, point: TrajectoryPoint)] {
        var traffic: [(Track, TrajectoryPoint)] = []
        for aircraft in aircraft {
            let isPinned = selection.pinnedAircraft.contains(aircraft.id)
            guard isPinned || traffic.count < Decluttering.maximumCount, let point = aircraft.point(at: date),
                selection.includes(aircraft.track, altitude: point.altitude, groundSpeed: point.groundSpeed)
            else { continue }
            traffic.append((aircraft.track, point))
        }
        return traffic.reversed()
    }
}

extension TrafficRecording {
    /// Takes the positions one after the other. All of them together would need several times as much memory as the recording.
    struct Builder {
        private let bounds: BoundingBox
        private let projection: MercatorProjection
        private var aircraft: [AircraftAddress: (latest: PositionReport, points: [Point], isOnMap: Bool)] = [:]
        private(set) var count = 0
        private(set) var lastDate = Date.distantPast

        init(bounds: BoundingBox, projection: MercatorProjection) {
            self.bounds = bounds
            self.projection = projection
        }

        /// - Parameter position: Not older than the previous ones.
        mutating func add(_ position: RecordedPosition) {
            let report = position.report
            let scale = projection.scale(at: report.position.latitude)
            let groundSpeed = report.groundSpeed ?? 0
            let point = Point(
                date: position.date,
                position: projection.point(of: report.position),
                speed: groundSpeed / 3600 * scale,
                groundSpeed: groundSpeed,
                heading: report.heading,
                altitude: report.altitude
            )
            let isOnMap = bounds.contains(report.position)
            if let index = aircraft.index(forKey: report.address) {
                aircraft.values[index].latest = report
                aircraft.values[index].points.append(point)
                if isOnMap { aircraft.values[index].isOnMap = true }
            } else {
                aircraft[report.address] = (report, [point], isOnMap)
            }
            count += 1
            lastDate = position.date
        }

        func recording(of period: ClosedRange<Date>) -> TrafficRecording {
            TrafficRecording(
                period: period,
                projection: projection,
                aircraft: aircraft.values.filter(\.isOnMap).map { Aircraft(track: Track($0.latest), points: $0.points) }
                    .sorted { ($0.track.mapPriority, $1.id) > ($1.track.mapPriority, $0.id) },
                bounds: bounds
            )
        }
    }
}

extension TrafficRecording.Aircraft {
    /// Returns `nil` while the aircraft was not received.
    package func point(at date: Date) -> TrajectoryPoint? {
        let nextIndex = points.partitionPoint { $0.date <= date }
        guard nextIndex > 0 else { return nil }
        let last = points[nextIndex - 1]
        guard nextIndex < points.count, last.canReach(points[nextIndex]) else {
            return date.timeIntervalSince(last.date) <= TrafficRecording.lingerDuration ? last.trajectoryPoint : nil
        }
        return last.interpolated(to: points[nextIndex], at: date)
    }
}

extension TrafficRecording.Point {
    fileprivate var trajectoryPoint: TrajectoryPoint {
        TrajectoryPoint(
            position: position,
            heading: heading ?? 0,
            groundSpeed: groundSpeed,
            altitude: altitude
        )
    }

    /// If an aircraft cannot have flown from one position to the next, one of them is wrong, or two aircraft use the same
    /// address.
    fileprivate func canReach(_ next: Self) -> Bool {
        let duration = next.date.timeIntervalSince(date)
        let expectedDistance = (speed + next.speed) / 2 * duration
        return duration <= TrafficRecording.maximumGap
            && position.distance(to: next.position) <= max(12, expectedDistance * 3)
    }

    /// The path is a cubic Hermite curve with the heading and the speed of both points. If these do not match the
    /// distance, it is a straight line.
    fileprivate func interpolated(to next: Self, at date: Date) -> TrajectoryPoint {
        let duration = next.date.timeIntervalSince(self.date)
        let t = date.timeIntervalSince(self.date) / duration
        func interpolate(_ a: Double, _ b: Double) -> Double { a + (b - a) * t }

        var result = trajectoryPoint
        result.position = LocalPoint(
            x: interpolate(position.x, next.position.x),
            y: interpolate(position.y, next.position.y)
        )
        result.groundSpeed = interpolate(groundSpeed, next.groundSpeed)
        if let a = altitude.feet, let b = next.altitude.feet {
            result.altitude = .feet(interpolate(a, b))
        }
        guard let heading, let nextHeading = next.heading else { return result }
        result.heading = heading + signedDegrees(nextHeading - heading) * t

        let expectedDistance = (speed + next.speed) / 2 * duration
        guard expectedDistance > 0.01, (0.5...1.6).contains(position.distance(to: next.position) / expectedDistance)
        else {
            return result
        }
        let (a, b) = (heading * radiansPerDegree, nextHeading * radiansPerDegree)
        let (startSpeed, endSpeed) = (speed * duration, next.speed * duration)
        let x = HermiteCurve(from: position.x, sin(a) * startSpeed, to: next.position.x, sin(b) * endSpeed)
        let y = HermiteCurve(from: position.y, cos(a) * startSpeed, to: next.position.y, cos(b) * endSpeed)
        result.position = LocalPoint(x: x.value(at: t), y: y.value(at: t))
        return result
    }
}
