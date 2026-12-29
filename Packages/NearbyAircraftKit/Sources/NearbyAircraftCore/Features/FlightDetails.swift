/// Everything that is known about an aircraft and its flight.
public struct FlightDetails: Sendable {
    public enum Route: Sendable, Equatable {
        /// A private or military flight has no schedule.
        case notApplicable
        case loading
        /// The server does not respond. The next attempt follows within about a minute.
        case unavailable
        case notFound
        case found(FlightRoute, currentLeg: FlightRoute.Leg)
        /// The aircraft is somewhere else. Most likely the airline has given the callsign to another flight.
        case implausible
    }

    public enum Reception: Sendable {
        /// The servers have not responded yet.
        case unknown
        case received
        case notReceived
        case noConnection
    }

    /// `nil` until the aircraft has been received. Remains available when it is no longer received.
    public fileprivate(set) var track: Track?
    public fileprivate(set) var reception = Reception.unknown
    /// The two-letter code of the country of registration.
    public fileprivate(set) var country: String?
    public fileprivate(set) var airline: Atlas.Airline?
    /// As on a ticket, such as `WN535`. `nil` if it is not known.
    public fileprivate(set) var flightNumber: String?
    public fileprivate(set) var route = Route.loading
    /// `nil` while the aircraft is not received.
    public fileprivate(set) var instruments: InstrumentReadings?
    /// The path in the last half hour, with a point every ten seconds.
    public fileprivate(set) var history: [HistoryPoint] = []
}

/// Loads the details of an aircraft for as long as they are displayed.
actor FlightDetailsLoader {
    /// The last attempt to load a route.
    private struct RouteAttempt {
        let callsign: ShortCode
        let time: Timestamp
        /// See ``RequestGateway/connections``.
        let connection: Int
        let result: Result<FlightRoute?, any Error>
    }

    private let address: AircraftAddress
    private let feeds: FeedPool
    private let routes: RouteService
    private let tracks: TrackStore
    private let environment: CoreEnvironment

    private var details = FlightDetails()
    /// The result of the last search, which matters while no server has reported the aircraft for a while.
    private var searchResult = FlightDetails.Reception.unknown
    private var routeAttempt: RouteAttempt?

    private static let instrumentsInterval: Seconds = 10
    private static let routeRetryInterval: Seconds = 60

    init(
        address: AircraftAddress,
        feeds: FeedPool,
        routes: RouteService,
        tracks: TrackStore,
        environment: CoreEnvironment
    ) {
        self.address = address
        self.feeds = feeds
        self.routes = routes
        self.tracks = tracks
        self.environment = environment
        details.country = Atlas.bundled.country(of: address)
    }

    /// Calls `onChange` with the current details until the task is cancelled.
    func run(onChange: @Sendable (FlightDetails) -> Void) async {
        var nextQuery = environment.clock.now
        while !Task.isCancelled {
            let snapshot = tracks.snapshots.revision
            details.history = await tracks.history(of: address)
            update(from: snapshot.value)
            onChange(details)
            if environment.clock.now >= nextQuery {
                await loadInstruments()
                nextQuery = environment.clock.now + Self.instrumentsInterval
            } else if let callsign = callsignOfMissingRoute {
                await loadRoute(of: callsign)
            } else {
                let timeout = nextQuery - environment.clock.now
                await tracks.snapshots.waitForChange(after: snapshot.number, timeout: timeout, environment.clock)
            }
        }
    }

    // MARK: Details

    private func update(from snapshot: TrackSnapshot) {
        if let track = snapshot[address] { details.track = track }
        let isReceived = details.track?.isCurrent(at: environment.clock.now) ?? false
        details.reception = isReceived ? .received : searchResult
        if !isReceived { details.instruments = nil }
        guard let track = details.track else { return }
        guard track.callsign.isAirlineCallsign else {
            (details.airline, details.flightNumber, details.route) = (nil, nil, .notApplicable)
            return
        }
        let code = track.callsign.prefix(3)
        if details.airline?.icao != code { details.airline = Atlas.bundled.airline(icao: code) }
        details.flightNumber = details.airline.flatMap { Self.flightNumber(of: track.callsign, $0) }
        details.route = route(of: track)
    }

    /// Callsigns such as `BAW4K` are only used on the radio and do not reveal the flight number.
    private static func flightNumber(of callsign: ShortCode, _ airline: Atlas.Airline) -> String? {
        let number = callsign.dropFirst(3).string
        let sellers = Airlines.sellers(for: airline.icao)
        let seller = sellers.isEmpty ? airline : sellers.count == 1 ? Atlas.bundled.airline(icao: sellers[0]) : nil
        guard let code = seller?.iata, !code.isEmpty, number.allSatisfy(\.isNumber) else { return nil }
        return code.string + number.trimmingPrefix { $0 == "0" }
    }

    private func route(of track: Track) -> FlightDetails.Route {
        guard let routeAttempt, routeAttempt.callsign == track.callsign else { return .loading }
        switch routeAttempt.result {
        case .failure: return .unavailable
        case .success(nil): return .notFound
        case .success(let route?):
            // An aircraft that is no longer received has not flown on forever.
            let time = min(environment.clock.now, track.timestamp + 120)
            return route.currentLeg(of: track, at: time).map { .found(route, currentLeg: $0) } ?? .implausible
        }
    }

    // MARK: Loading

    /// The response also contains the position, so the details stay up to date even if nothing else observes the area.
    private func loadInstruments() async {
        let isUserWaiting = details.reception == .unknown
        searchResult = .notReceived
        // The servers cannot search for an address that a ground station has made up.
        guard !address.isSynthetic else { return }
        do {
            let scan = try await feeds.find(.address(address), priority: isUserWaiting ? .immediate : .routine)
            await tracks.ingest(scan)
            details.instruments = scan.instruments ?? details.instruments
        } catch {
            searchResult = .noConnection
        }
    }

    private var callsignOfMissingRoute: ShortCode? {
        guard let callsign = details.track?.callsign, callsign.isAirlineCallsign else { return nil }
        guard let routeAttempt, routeAttempt.callsign == callsign else { return callsign }
        guard case .failure = routeAttempt.result else { return nil }
        let isDue = environment.clock.now - routeAttempt.time > Self.routeRetryInterval
        return isDue || routeAttempt.connection != feeds.connections.revision.number ? callsign : nil
    }

    private func loadRoute(of callsign: ShortCode) async {
        let connection = feeds.connections.revision.number
        let result: Result<FlightRoute?, any Error>
        do {
            result = .success(try await routes.route(of: callsign))
        } catch {
            result = .failure(error)
        }
        routeAttempt = RouteAttempt(
            callsign: callsign,
            time: environment.clock.now,
            connection: connection,
            result: result
        )
    }
}
