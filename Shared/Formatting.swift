import Foundation
import NearbyAircraftCore
import NearbyAircraftPresentation

extension UnitSystem {
    func text(altitude: Altitude) -> String {
        switch altitude {
        case .ground: String(localized: "On the ground")
        case .unknown: String(localized: "Unknown altitude")
        case .feet(let feet): text(length: feet)
        }
    }

    /// What a followed flight is doing.
    func text(status: FollowedFlight.Status, altitude: Altitude, speed: Knots) -> String {
        switch status {
        case .searching: String(localized: "Searching for the flight")
        case .airborne: [text(altitude: altitude), text(speed: speed)].joined(separator: "  ")
        case .onGround: String(localized: "On the ground")
        case .notReceived: String(localized: "Not received at the moment")
        case .noConnection: String(localized: "No connection to the aircraft databases")
        case .landed: String(localized: "Landed")
        case .presumablyLanded: String(localized: "Has probably landed")
        }
    }

    func text(length: Feet) -> String { Self.text(self.length(length), fractionLength: 0) }

    func text(distance: NauticalMiles) -> String {
        Self.text(self.distance(distance), fractionLength: distance < 10 ? 1 : 0)
    }

    /// For a distance that somebody has chosen. Whole numbers have no fraction, because it does not change all the time.
    func text(limit: NauticalMiles) -> String {
        let distance = self.distance(limit)
        let isWhole = abs(distance.value - distance.value.rounded()) < 0.05
        return Self.text(distance, fractionLength: isWhole || distance.value >= 10 ? 0 : 1)
    }

    func text(speed: Knots) -> String { Self.text(self.speed(speed), fractionLength: 0) }

    func text(verticalRate: FeetPerMinute) -> String {
        Self.text(self.verticalRate(verticalRate), fractionLength: self == .metric ? 1 : 0)
    }

    func text(celsius: Double) -> String { Self.text(temperature(celsius: celsius), fractionLength: 0) }

    func text(hectopascals: Double) -> String {
        Self.text(pressure(hectopascals: hectopascals), fractionLength: self == .imperial ? 2 : 0)
    }

    func text(visibility: Double, isMinimum: Bool) -> String {
        let text = Self.text(self.visibility(miles: visibility), fractionLength: visibility < 3 ? 2 : 0)
        return isMinimum ? String(localized: "\(text) or more") : text
    }

    /// - Parameter direction: Where the wind comes from, or `nil` if it is variable.
    func text(wind speed: Knots, from direction: Degrees?) -> String {
        [direction?.headingText, text(speed: speed)].compactMap(\.self).joined(separator: ", ")
    }

    /// Where the wind comes from and its speed, such as `250° 90 kn`. Nobody knows them more exactly than to 10.
    func text(wind: UpperAir.Wind) -> String {
        let speed = self.speed(wind.speed)
        let roundedSpeed = Measurement(value: 10 * (speed.value / 10).rounded(), unit: speed.unit)
        if roundedSpeed.value == 0 { return String(localized: "Calm") }
        let direction = (10 * (wind.direction / 10).rounded()).headingText
        return "\(direction) \(Self.text(roundedSpeed, fractionLength: 0))"
    }

    private static func text<UnitType: Dimension>(_ value: Measurement<UnitType>, fractionLength: Int) -> String {
        value.formatted(
            .measurement(
                width: .abbreviated,
                usage: .asProvided,
                numberFormatStyle: .number.precision(.fractionLength(fractionLength))
            )
        )
    }
}

extension Track {
    /// The name of the type, or that of the flight if the type is unknown.
    var typeName: String { Atlas.bundled.aircraftType(type)?.name ?? name }
}

extension Degrees {
    /// Such as `NW`.
    var compassText: String { Compass.abbreviation(for: self) }

    /// Such as `northwest`.
    var directionName: String {
        let names: [LocalizedStringResource] = [
            "north", "northeast", "east", "southeast", "south", "southwest", "west", "northwest",
        ]
        return String(localized: names[Compass.octant(of: self)])
    }

    /// Such as `305°`.
    var headingText: String { (Int(compassDegrees(self).rounded()) % 360).degreesText }

    /// Such as `12°`.
    var angleText: String { Int(rounded()).degreesText }
}

extension Int {
    fileprivate var degreesText: String { formatted() + "°" }
}
