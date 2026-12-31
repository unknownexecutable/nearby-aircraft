/// Which aircraft the user will hear in the next minutes, and when it is quiet.
public struct NoiseForecast: Sendable {
    public struct Noise: Sendable, Identifiable {
        public let track: Track
        public let period: ClosedRange<Timestamp>
        /// Of the loudest moment, in dB(A).
        public let level: Double

        public var id: AircraftAddress { track.address }
    }

    /// In the order in which they begin.
    public let noises: [Noise]
    /// Nobody can tell what comes after it.
    public let end: Timestamp

    /// Whether a quiet period ends because of an aircraft, and not only because the forecast ends.
    public func isEndKnown(of period: ClosedRange<Timestamp>) -> Bool { period.upperBound < end }

    /// Returns the first period without a noise that is not over at a time, or `nil` if there is none.
    public func quietPeriod(after time: Timestamp) -> ClosedRange<Timestamp>? {
        var start = time
        for noise in noises {
            if noise.period.lowerBound - start >= Self.minimumQuiet { return start...noise.period.lowerBound }
            start = max(start, noise.period.upperBound)
        }
        return end - start >= Self.minimumQuiet ? start...end : nil
    }

    /// Shorter pauses are of no use.
    private static let minimumQuiet: Seconds = 15
}

extension SkyScene {
    /// - Parameter level: What the user does not mind, in dB(A).
    public func noiseForecast(above level: Double) -> NoiseForecast {
        let end = timestamp + Self.validity
        let noises = flights.compactMap { flight in
            flight.audiblePeriod(above: level, for: groundElevation).map { period, loudest in
                NoiseForecast.Noise(track: flight.track, period: period, level: loudest)
            }
        }
        return NoiseForecast(
            noises: noises.filter { $0.period.lowerBound < end }
                .sorted { ($0.period.lowerBound, $0.id) < ($1.period.lowerBound, $1.id) },
            end: end
        )
    }
}

extension Flight {
    /// From the first to the last moment in which the aircraft can be heard at the center of the scene.
    fileprivate func audiblePeriod(
        above level: Double,
        for observerAltitude: Feet
    ) -> (period: ClosedRange<Timestamp>, loudest: Double)? {
        var result: (period: ClosedRange<Timestamp>, loudest: Double)?
        var lastAltitude: Feet?
        let step = Trajectory.stepDuration
        for (index, point) in trajectory.points.enumerated() {
            guard let altitude = point.altitude.feet else { continue }
            let verticalRate = lastAltitude.map { (altitude - $0) / step * 60 } ?? track.verticalRate
            lastAltitude = altitude
            let sound = ArrivingSound(
                of: track.airframe,
                distance: point.position.distance,
                height: max(0, altitude - observerAltitude),
                altitude: max(altitude, observerAltitude),
                verticalRate: verticalRate
            )
            guard sound.level > level else { continue }
            let time = trajectory.start + Double(index) * step + sound.delay
            guard let current = result else {
                result = (time...time, sound.level)
                continue
            }
            result = (
                min(current.period.lowerBound, time)...max(current.period.upperBound, time),
                max(current.loudest, sound.level)
            )
        }
        return result
    }
}
