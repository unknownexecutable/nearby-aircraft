/// The weather and the traffic at an airport.
public struct AirportBoard: Sendable {
    public struct Arrival: Sendable, Identifiable {
        public let track: Track
        /// Without the airport, such as `28R`.
        public let runway: String
        /// When the aircraft crosses the threshold.
        public let time: Timestamp

        public var id: AircraftAddress { track.address }
    }

    public struct Departure: Sendable, Identifiable {
        public let track: Track
        /// From the airport.
        public let distance: NauticalMiles

        public var id: AircraftAddress { track.address }
    }

    /// Of the traffic.
    public internal(set) var coverage = Coverage.loading
    public internal(set) var weather: WeatherReport?
    /// In chronological order.
    public private(set) var arrivals: [Arrival] = []
    /// The closest ones first.
    public private(set) var departures: [Departure] = []
    public private(set) var groundCount = 0
    /// The runways on which aircraft land, the busiest ones first.
    public private(set) var landingRunways: [String] = []

    static let radius: NauticalMiles = 40

    public init() {}

    /// Whether there is no traffic. Aircraft on the map are known before the servers have responded.
    public var isEmpty: Bool { arrivals.isEmpty && departures.isEmpty && groundCount == 0 }

    /// - Parameters:
    ///   - scene: The surroundings of the airport with the traffic on the ground.
    ///   - origins: All airports that an aircraft in the scene can have departed from.
    mutating func update(for airport: Atlas.Airport, from scene: SkyScene, _ origins: DepartureAirports) {
        let prefix = airport.code.string + " "
        arrivals = scene.landings.filter { $0.runway.hasPrefix(prefix) }.map { landing in
            Arrival(track: landing.track, runway: String(landing.runway.dropFirst(prefix.count)), time: landing.time)
        }
        landingRunways = Dictionary(grouping: arrivals, by: \.runway)
            .sorted { ($0.value.count, $1.key) > ($1.value.count, $0.key) }.map(\.key)

        departures = []
        groundCount = 0
        for flight in scene.flights where flight.track.isCurrent(at: scene.timestamp) {
            let track = flight.track
            let distance = flight.trajectory.points[0].position.distance
            if track.altitude.isGround {
                if distance < 3 { groundCount += 1 }
            } else if flight.trajectory.landing == nil, track.hasRecentlyDeparted(at: scene.timestamp),
                origins.origin(of: track)?.id == airport.id
            {
                departures.append(Departure(track: track, distance: distance))
            }
        }
        departures.sort { $0.distance < $1.distance }
    }
}

extension Track {
    /// Whether the aircraft has climbed since it was first seen, at most ten minutes ago.
    fileprivate func hasRecentlyDeparted(at time: Timestamp) -> Bool {
        guard let firstSighting, time - firstSighting.timestamp < 600, let altitude = altitude.feet else {
            return false
        }
        return altitude > firstSighting.altitude + 300 || verticalRate > 400
    }
}

/// Loads the board of an airport for as long as it is displayed.
actor AirportBoardLoader {
    private let airport: Atlas.Airport
    private let area: CoverageArea
    private lazy var origins = DepartureAirports(around: area)
    private let feeds: FeedPool
    private let weather: WeatherService
    private let tracks: TrackStore
    private let environment: CoreEnvironment

    private var board = AirportBoard()
    private var scene: SkyScene?

    private static let trafficInterval: Seconds = 10
    private static let weatherRetryInterval: Seconds = 60

    init(
        airport: Atlas.Airport,
        feeds: FeedPool,
        weather: WeatherService,
        tracks: TrackStore,
        environment: CoreEnvironment
    ) {
        self.airport = airport
        self.feeds = feeds
        self.weather = weather
        self.tracks = tracks
        self.environment = environment
        area = CoverageArea(center: airport.coordinate, radius: AirportBoard.radius)
    }

    /// Calls `onChange` with the current board until the task is cancelled.
    func run(onChange: @escaping @Sendable (AirportBoard) -> Void) async {
        await withDiscardingTaskGroup { group in
            group.addTask { await self.updateTraffic(onChange) }
            group.addTask { await self.updateWeather(onChange) }
        }
    }

    private func updateTraffic(_ onChange: @Sendable (AirportBoard) -> Void) async {
        let query = FeedQuery.around(CoarseCoordinate(airport.coordinate), radius: Int(AirportBoard.radius))
        var failureCount = 0
        while !Task.isCancelled {
            let connection = feeds.connections.revision.number
            updateBoard()
            onChange(board)
            do {
                let isUserWaiting = board.coverage == .loading
                await tracks.ingest(try await feeds.scan(query, priority: isUserWaiting ? .immediate : .routine))
                failureCount = 0
                board.coverage = .complete
                updateBoard()
            } catch {
                // The next round tries again. A single failure says little.
                failureCount += 1
                if failureCount > 1 { board.coverage = .failing }
            }
            onChange(board)
            await feeds.connections.waitForChange(after: connection, timeout: Self.trafficInterval, environment.clock)
        }
    }

    private func updateBoard() {
        let scene = SkyScene(
            of: tracks.snapshot,
            in: area,
            at: environment.clock.now,
            includesGroundTraffic: true,
            previous: scene
        )
        self.scene = scene
        board.update(for: airport, from: scene, origins)
    }

    private func updateWeather(_ onChange: @Sendable (AirportBoard) -> Void) async {
        while !Task.isCancelled {
            let connection = feeds.connections.revision.number
            var delay = WeatherService.maximumAge
            do {
                board.weather = try await weather.report(at: airport.icao)
                onChange(board)
            } catch {
                delay = Self.weatherRetryInterval
            }
            await feeds.connections.waitForChange(after: connection, timeout: delay, environment.clock)
        }
    }
}
