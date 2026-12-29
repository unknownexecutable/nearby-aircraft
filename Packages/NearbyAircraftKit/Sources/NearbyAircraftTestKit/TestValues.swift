import NearbyAircraftCore

extension Coordinate {
    package static let sanFrancisco = Coordinate(clampingLatitude: 37.77, longitude: -122.42)
}

extension AircraftAddress {
    package static let test = AircraftAddress(rawValue: 0xA00001)
}

extension PositionReport {
    /// Returns the report of an aircraft over San Francisco that flies east at 400 knots, with some changes.
    package static func test(
        _ address: AircraftAddress = .test,
        at position: Coordinate = .sanFrancisco,
        after elapsed: Seconds = 0,
        _ change: (inout PositionReport) -> Void = { _ in }
    ) -> PositionReport {
        var report = PositionReport(address: address, position: position, timestamp: Timestamp(seconds: elapsed))
        report.altitude = .feet(10_000)
        report.groundSpeed = 400
        report.heading = 90
        change(&report)
        return report
    }
}
