import Foundation
import NearbyAircraftCore
import NearbyAircraftPresentation

// What the voice says, and Siri if nobody looks at the screen.

extension TrafficCall {
    /// Such as `Boeing seven thirty-seven, Southwest Airlines, 2 o'clock, 3 miles. 4,500 feet, flying south.`
    func text(_ units: UnitSystem) -> String {
        let name = type?.spokenName ?? String(localized: "An aircraft")
        let distance = units.spokenText(distance: distance)
        let whereabouts =
            switch place {
            case .overhead: String(localized: "overhead")
            case .clock(let hour): String(localized: "\(hour) o'clock, \(distance)")
            case .direction(let azimuth): String(localized: "\(distance) to the \(azimuth.directionName)")
            }
        let movement = [
            altitude.map(units.spokenText(altitude:)),
            heading.map { String(localized: "flying \($0.directionName)") },
        ]
        return [[name, airline, whereabouts], movement].map { $0.compactMap(\.self).joined(separator: ", ") }
            .filter { !$0.isEmpty }.map { $0 + "." }.joined(separator: " ")
    }
}

extension FollowedFlight {
    /// Such as `Following United Airlines 1234. 34,000 feet.`
    func text(_ units: UnitSystem) -> String {
        let altitude = track?.altitude ?? .unknown
        let status =
            if status == .airborne, let altitude = altitude.feet {
                units.spokenText(altitude: altitude)
            } else {
                units.text(status: status, altitude: altitude, speed: track?.groundSpeed ?? 0)
            }
        return String(localized: "Following \(fullName). \(status).")
    }
}

extension UnitSystem {
    /// In whole miles or kilometers.
    func spokenText(distance: NauticalMiles) -> String {
        let distance = self.distance(distance)
        if distance.value < 1 {
            return self == .metric ? String(localized: "less than a kilometer") : String(localized: "less than a mile")
        }
        return Self.spokenText(distance, .number.precision(.fractionLength(0)))
    }

    /// Rounded to hundreds.
    func spokenText(altitude: Feet) -> String {
        Self.spokenText(length(altitude), .number.precision(.fractionLength(0)).rounded(increment: 100))
    }

    private static func spokenText(
        _ length: Measurement<UnitLength>,
        _ style: FloatingPointFormatStyle<Double>
    ) -> String {
        length.formatted(.measurement(width: .wide, usage: .asProvided, numberFormatStyle: style))
    }
}
