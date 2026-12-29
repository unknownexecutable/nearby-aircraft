@testable import NearbyAircraftCore

extension Coordinate {
    static func random(maximumLatitude: Degrees = 90, using random: inout some RandomNumberGenerator) -> Coordinate {
        Coordinate(
            clampingLatitude: .random(in: -maximumLatitude...maximumLatitude, using: &random),
            longitude: .random(in: -180...180, using: &random)
        )
    }
}

extension [UInt8] {
    /// Returns bytes that are usually not valid in any format.
    static func random(maximumCount: Int, using random: inout some RandomNumberGenerator) -> [UInt8] {
        (0..<Int.random(in: 0...maximumCount, using: &random)).map { _ in .random(in: .min ... .max, using: &random) }
    }
}
