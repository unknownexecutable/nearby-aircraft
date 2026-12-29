@testable import NearbyAircraftCore

// The parts that several files with reference data have in common.

extension LocalPoint: Decodable {
    /// An array of `x` and `y`.
    public init(from decoder: any Decoder) throws {
        var container = try decoder.unkeyedContainer()
        self.init(x: try container.decode(Double.self), y: try container.decode(Double.self))
    }
}

extension Airframe: Decodable {}

/// A number of feet, `"ground"`, or `null` if it is unknown.
struct ReferenceAltitude: Decodable {
    let altitude: Altitude

    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            altitude = .unknown
        } else if let feet = try? container.decode(Feet.self) {
            altitude = .feet(feet)
        } else {
            altitude = try container.decode(String.self) == "ground" ? .ground : .unknown
        }
    }
}

struct ReferenceMap: Decodable {
    let location: Coordinate
    let runways: [ReferenceRunway]
}

struct ReferenceRunway: Decodable {
    let threshold: LocalPoint
    let heading: Degrees
    let length: NauticalMiles
    let name: String
}
