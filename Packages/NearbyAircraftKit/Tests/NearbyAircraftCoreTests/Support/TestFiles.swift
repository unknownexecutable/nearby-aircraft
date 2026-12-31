import Foundation

@testable import NearbyAircraftCore

/// The files that belong to the tests.
enum TestFiles {
    /// - Parameter path: The path in the resources, such as `Fixtures/sf-map.json`.
    static func data(_ path: String) throws -> Data {
        try Data(contentsOf: Bundle.module.bundleURL.appending(path: "Resources/" + path))
    }

    /// Returns the reference data of a feature, which consists of inputs and the expected results.
    static func reference<Value: Decodable>(_ name: String) throws -> Value {
        try JSONDecoder().decode(Value.self, from: data("Reference/\(name).json"))
    }

    /// Returns the response that the real server has sent for the base map of a location.
    static func recordedBaseMap(_ location: String) throws -> Data {
        try data("Fixtures/\(location)-map.json")
    }

    /// Returns the list that a server would have sent for 40 miles around an airport at a moment of December 26, 2026.
    ///
    /// It comes from the archive of adsb.lol (Open Database License 1.0). Private aircraft have lost their names.
    static func recordedTraffic(_ place: String) throws -> ReadsbList<ReadsbAircraft> {
        try JSONDecoder().decode(ReadsbList<ReadsbAircraft>.self, from: data("Fixtures/\(place)-traffic.json"))
    }
}
