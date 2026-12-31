import Foundation

/// An aircraft that the user has probably heard.
public struct HeardAircraft: Sendable, Identifiable {
    public let track: Track
    /// When the user has heard it best.
    public let time: Timestamp
    /// An estimate, in dB(A).
    public let level: Double
    /// Where it was when it made that sound.
    public let position: LocalPoint
    public let altitude: Feet
    /// How long the sound was on its way.
    public let delay: Seconds

    public var id: AircraftAddress { track.address }

    /// The level of a quiet night. Nobody notices anything below it.
    static let minimumLevel = 35.0
}

extension ObservedAircraft {
    /// Returns when the user has heard the aircraft best in a period.
    ///
    /// - Parameter observer: The altitude is that of the ground.
    func loudestMoment(
        in period: ClosedRange<Timestamp>,
        for observer: (location: Coordinate, altitude: Feet)
    ) -> HeardAircraft? {
        let projection = LocalProjection(center: observer.location)
        var loudest: HeardAircraft?
        var last: (time: Timestamp, altitude: Feet)?
        // The sound of an aircraft ten miles away needs almost a minute.
        for offset in stride(from: -60, through: period.upperBound - period.lowerBound, by: 2) as StrideThrough<Seconds>
        {
            let time = period.lowerBound + offset
            guard let (coordinate, altitude) = position(at: time) ?? positionBeforeFirstReport(at: time) else {
                continue
            }
            let verticalRate = last.map { (altitude - $0.altitude) / (time - $0.time) * 60 } ?? 0
            last = (time, altitude)
            let position = projection.point(of: coordinate)
            let sound = ArrivingSound(
                of: track.airframe,
                distance: position.distance,
                height: max(0, altitude - observer.altitude),
                altitude: max(altitude, observer.altitude),
                verticalRate: verticalRate
            )
            guard period.contains(time + sound.delay),
                sound.level > max(loudest?.level ?? 0, HeardAircraft.minimumLevel)
            else { continue }
            loudest = HeardAircraft(
                track: track,
                time: time + sound.delay,
                level: sound.level,
                position: position,
                altitude: altitude,
                delay: sound.delay
            )
        }
        return loudest
    }

    /// Returns where the aircraft has most likely been before it was received for the first time.
    ///
    /// Many people open the app because they hear something, and then want to know what has made that sound.
    func positionBeforeFirstReport(at time: Timestamp) -> (coordinate: Coordinate, altitude: Feet)? {
        guard let first = history.first, let altitude = first.altitude.feet, let heading = first.heading,
            (0...120).contains(first.timestamp - time)
        else { return nil }
        let elapsed = time - first.timestamp
        let distance = first.groundSpeed * elapsed / 3600
        let angle = heading * radiansPerDegree
        let point = LocalPoint(x: sin(angle) * distance, y: cos(angle) * distance)
        // Later, the vertical rate says nothing about that time any more.
        let verticalRate = track.timestamp - first.timestamp < 60 ? track.verticalRate : 0
        return (
            LocalProjection(center: first.position).coordinate(of: point),
            max(0, altitude + verticalRate * elapsed / 60)
        )
    }
}
