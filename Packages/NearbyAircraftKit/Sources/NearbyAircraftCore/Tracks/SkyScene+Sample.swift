extension SkyScene {
    /// Returns made-up aircraft around San Francisco. The widget gallery shows them, because a real scene would take seconds.
    public static func sample(at time: Timestamp) -> SkyScene {
        let center = Coordinate(clampingLatitude: 37.7, longitude: -122.35)
        let projection = LocalProjection(center: center)
        let aircraft: [(callsign: ShortCode, x: NauticalMiles, y: NauticalMiles, heading: Degrees)] = [
            ("UAL535", 1, 2, 298), ("SWA1207", 6, -4, 298), ("ASA330", -5, 6, 20), ("DAL2114", -7, -5, 150),
            ("N172SP", 3, 7, 230), ("BAW286", 8, 5, 60),
        ]
        let reports = aircraft.enumerated().map { index, aircraft in
            let position = projection.coordinate(of: LocalPoint(x: aircraft.x, y: aircraft.y))
            let address = AircraftAddress(rawValue: UInt32(index + 1))
            var report = PositionReport(address: address, position: position, timestamp: time)
            report.callsign = aircraft.callsign
            report.heading = aircraft.heading
            report.groundSpeed = 240
            report.altitude = .feet(6000)
            return report
        }
        let area = CoverageArea(center: center, radius: 10)
        return SkyScene(of: TrackSnapshot(of: reports), in: area, at: time)
    }
}
