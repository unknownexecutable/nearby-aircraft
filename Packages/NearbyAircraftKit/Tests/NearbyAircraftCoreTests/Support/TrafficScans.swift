@testable import NearbyAircraftCore

extension TrafficScan {
    static func test(
        _ reports: [PositionReport],
        after elapsed: Seconds = 0,
        from provider: FeedProvider = .adsbLol,
        coverage: CoverageArea? = nil
    ) -> TrafficScan {
        TrafficScan(provider: provider, coverage: coverage, timestamp: Timestamp(seconds: elapsed), reports: reports)
    }
}

extension SkyScene {
    static func test(_ flights: [Flight], radius: NauticalMiles = 14) -> SkyScene {
        let center = Coordinate(clampingLatitude: 0, longitude: 0)
        return SkyScene(
            area: CoverageArea(center: center, radius: radius),
            timestamp: .zero,
            flights: flights,
            landings: [],
            overheadPasses: [],
            magneticVariation: nil,
            runwaySet: RunwaySet(projection: LocalProjection(center: center), runways: [])
        )
    }
}

extension Flight {
    /// Returns the flight of an aircraft that keeps its speed and heading.
    static func test(_ report: PositionReport, from position: LocalPoint) -> Flight {
        let state = MotionState(
            position: position,
            heading: report.heading,
            groundSpeed: report.groundSpeed ?? 0,
            altitude: .feet(5000),
            airframe: .lightSingle
        )
        let trajectory = Trajectory(from: state, at: .zero, runways: [])
        return Flight(track: Track(report), trajectory: trajectory, closestDistance: 0)
    }
}
