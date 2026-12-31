import Foundation
import NearbyAircraftCore

/// What the voice says about an aircraft.
public struct TrafficCall: Sendable {
    public enum Place: Sendable, Equatable {
        case overhead
        /// From 1 to 12, as on a clock. The user looks at the 12.
        case clock(Int)
        /// Clockwise from north. The device does not know where the user looks.
        case direction(Degrees)
    }

    /// `nil` if it is unknown.
    public let type: AircraftType?
    /// The name of the airline.
    public let airline: String?
    public let place: Place
    public let distance: NauticalMiles
    public let altitude: Feet?
    public let heading: Degrees?

    private init(for track: Track, at place: Place, distance: NauticalMiles, _ altitude: Feet?, _ heading: Degrees?) {
        type = Atlas.bundled.aircraftType(track.type)
        airline = track.airline.flatMap { Atlas.bundled.airline(icao: $0)?.name }
        self.place = place
        self.distance = distance
        self.altitude = altitude
        self.heading = heading
    }

    /// - Parameter facing: Where the user looks, clockwise from north, or `nil` if the device does not know it.
    public init(for flight: NearbyFlight, facing: Degrees?) {
        let position = flight.skyPosition
        let place: Place =
            if position.elevation > 70 {
                .overhead
            } else if let facing {
                .clock(Self.hour(signedDegrees(position.azimuth - facing)))
            } else {
                .direction(position.azimuth)
            }
        self.init(
            for: flight.track,
            at: place,
            distance: flight.distance,
            flight.altitude.feet,
            flight.track.heading
        )
    }

    /// Tells where the aircraft was when it made the sound.
    public init(for heard: HeardAircraft) {
        self.init(
            for: heard.track,
            at: .direction(heard.position.bearing),
            distance: heard.position.distance,
            heard.altitude,
            nil
        )
    }

    private static func hour(_ angle: Degrees) -> Int {
        let hour = (Int((angle / 30).rounded()) + 12) % 12
        return hour == 0 ? 12 : hour
    }
}

extension AircraftType {
    private static let romanNumerals = [
        "II": "two", "III": "three", "IV": "four", "V": "five", "VI": "six", "X": "ten",
    ]

    /// The name as people say it in English, such as `Boeing seven thirty-seven`. The voice would read each number as a whole.
    public var spokenName: String {
        name.replacing(/\s\([^)]*\)/, with: "").split(separator: " ").map { word in
            // Nobody hears the difference between a 737-700 and a 737-800.
            let model = word.wholeMatch(of: /([A-Z]?\d{3})-\w+/)?.1 ?? word
            if let numeral = Self.romanNumerals[String(model)] { return numeral }
            return model.matches(of: /\d+|[^\d-]+/).map { part in
                if part.0.first?.isWholeNumber ?? false { return SpokenNumber.text(part.0) }
                if part.0 == "MAX" { return "Max" }
                let isAbbreviation = part.0.count < 4 && part.0 == part.0.uppercased()
                return isAbbreviation ? part.0.map(String.init).joined(separator: " ") : String(part.0)
            }.joined(separator: " ")
        }.joined(separator: " ")
    }
}
