import Foundation

/// The sound of an aircraft when it arrives at somebody on the ground.
struct ArrivingSound: Sendable {
    /// How long it was on its way.
    let delay: Seconds
    /// An estimate, in dB(A).
    let level: Double

    /// - Parameters:
    ///   - distance: Over the ground.
    ///   - height: Above the observer.
    ///   - altitude: Above sea level.
    ///   - verticalRate: When the sound was made. A climb needs more power, and a descent less.
    init(
        of airframe: Airframe,
        distance: NauticalMiles,
        height: Feet,
        altitude: Feet,
        verticalRate: FeetPerMinute
    ) {
        let slantRange = hypot(distance, height / feetPerNauticalMile)
        // With a steady change of the temperature, the average speed is the mean of those at both ends.
        let speed = (Self.speed(at: altitude) + Self.speed(at: altitude - height)) / 2
        delay = slantRange / speed * 3600
        let power = verticalRate > 500 ? 4 : verticalRate < -300 ? airframe.descentPower : 0
        // The sound spreads out, and the air absorbs the high frequencies. Together, that is 9 dB for twice the distance.
        level = airframe.loudness + power - 30 * log10(max(100, slantRange * feetPerNauticalMile) / 1000)
    }

    /// The speed of sound in the standard atmosphere, which has a constant temperature above 36,000 feet.
    static func speed(at altitude: Feet) -> Knots {
        let temperature = 288.15 - 0.001_981_2 * min(altitude, 36_089)
        return 661.5 * (temperature / 288.15).squareRoot()
    }
}

extension Airframe {
    /// The level on the ground when such an aircraft flies past at a distance of 1,000 feet, in dB(A).
    ///
    /// These are typical values, near those of the noise certificates of the most common types. The types of a kind differ by up
    /// to 6 dB, and the weather changes the level as much.
    fileprivate var loudness: Double {
        switch self {
        case .lightSingle: 72
        case .lightTwin: 75
        case .helicopter: 75
        case .propellerAirliner: 75
        case .businessJet: 78
        case .propellerTransport: 80
        case .narrowbody: 82
        case .widebody: 85
        case .fourEngineAirliner, .jetTransport: 88
        case .longWing: 90
        case .fighter: 105
        }
    }

    /// How much louder it is in a descent, in dB.
    fileprivate var descentPower: Double {
        switch self {
        // The rotor meets the air that it has just pushed down.
        case .helicopter: 0
        case .lightSingle, .lightTwin, .propellerAirliner, .propellerTransport: -5
        // The engines nearly idle.
        case .businessJet, .narrowbody, .widebody, .fourEngineAirliner, .jetTransport, .longWing, .fighter: -11
        }
    }
}
