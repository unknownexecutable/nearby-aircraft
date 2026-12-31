import Foundation

/// A flight that the user follows, wherever it is.
public struct FollowedFlight: Sendable {
    public enum Status: Sendable, Codable {
        /// The servers have not responded yet.
        case searching
        case airborne
        case onGround
        /// No server receives the aircraft at the moment.
        case notReceived
        /// No server responds.
        case noConnection
        case landed
        /// Nobody has received it since a time before which it must have landed.
        case presumablyLanded

        /// Whether the flight is not followed any further.
        public var isOver: Bool { self == .landed || self == .presumablyLanded }
    }

    /// The callsign or the registration, or the address if the aircraft sends neither.
    public internal(set) var name: String
    /// When the user has begun to follow it.
    package let startDate: Date
    public internal(set) var status = Status.searching
    /// Remains available when the aircraft is no longer received.
    public internal(set) var track: Track?
    /// The traffic around the flight. The center is ahead of it.
    public internal(set) var scene: SkyScene?

    /// Where and when it will land or has landed, if that can be predicted.
    public internal(set) var landing: PredictedLanding?
}

public actor FlightFollower {
    /// `nil` if no flight is followed.
    package nonisolated let flight = AsyncCurrentValue<FollowedFlight?>(nil)

    private let feeds: FeedPool
    private let routes: RouteService
    private let tracks: TrackStore
    private let database: Database
    private let environment: CoreEnvironment

    /// How the flight is recognized. It is stored, so that the app can continue after a restart.
    private struct Target: Codable, Equatable {
        /// The callsigns or registrations that the flight can have, the most likely one first. When the aircraft has been
        /// found, only the right one is left. Empty if the aircraft sends neither.
        var identifiers: [ShortCode]
        /// `nil` until the aircraft has been found.
        var address: AircraftAddress?
        let startDate: Date
        var hasDeparted = false
        /// From then on, the flight counts as landed if nobody receives it in the air. At many airports, aircraft are not received
        /// on the ground.
        var latestLandingDate: Date?

        var name: String { identifiers.first?.string ?? address?.digits.uppercased() ?? "" }

        var queries: [FeedQuery] {
            let queries = FeedQuery.named(identifiers)
            return queries.isEmpty ? address.map { [.address($0)] } ?? [] : queries
        }

        func identifier(of track: Track) -> ShortCode? {
            identifiers.first { $0 == track.callsign || $0 == track.registration }
        }

        func matches(_ track: Track) -> Bool {
            let isSameAircraft = track.address == address
            if identifiers.isEmpty { return isSameAircraft }
            // Before the departure, another aircraft can take over the flight. After it, the callsign belongs to the flight
            // of the next day.
            if hasDeparted, !isSameAircraft { return false }
            return identifier(of: track) != nil || track.callsign.isEmpty && isSameAircraft
        }
    }

    private var target: Target?
    /// Whether ``target`` has been loaded, even if there is none.
    private var isTargetKnown = false
    /// Changes whenever the user chooses a flight or stops following it.
    private let selection = AsyncCurrentValue(0)
    /// The route of the last callsign for which the server has responded.
    private var route: (callsign: ShortCode, route: FlightRoute?)?
    private var failureCount = 0

    private static let interval: Seconds = 10
    /// The time until the next attempt if the servers or the database are not available.
    private static let retryInterval: Seconds = 30
    /// The longest flights take 19 hours, and a flight can be chosen long before it departs.
    private static let maximumDuration: Seconds = 36 * 3600
    private static let storageKey = "followedFlight"

    init(
        feeds: FeedPool,
        routes: RouteService,
        tracks: TrackStore,
        database: Database,
        environment: CoreEnvironment
    ) {
        self.feeds = feeds
        self.routes = routes
        self.tracks = tracks
        self.database = database
        self.environment = environment
    }

    // MARK: Choosing a flight

    // These functions throw if the choice cannot be stored. It counts nevertheless, but only until the app is terminated.

    /// Follows a flight that is given as a flight number, a callsign or a registration in any common notation.
    ///
    /// - Returns: `false` if the text cannot be any of these.
    @discardableResult
    package func follow(_ text: String) async throws -> Bool {
        let identifiers = FlightIdentifier.flights(for: text)
        guard !identifiers.isEmpty else { return false }
        try await select(Target(identifiers: identifiers, startDate: environment.clock.date))
        return true
    }

    func follow(_ track: Track) async throws {
        let identifiers = track.identifier.map { [$0] } ?? []
        let now = environment.clock.date
        try await select(Target(identifiers: identifiers, address: track.address, startDate: now), track)
    }

    /// Follows an aircraft of which nothing else is known.
    func follow(_ address: AircraftAddress) async throws {
        try await select(Target(identifiers: [], address: address, startDate: environment.clock.date))
    }

    package func stop() async throws { try await select(nil) }

    private func select(_ target: Target?, _ track: Track? = nil) async throws {
        start(target, track)
        try await store()
    }

    private func start(_ target: Target?, _ track: Track? = nil) {
        self.target = target
        isTargetKnown = true
        failureCount = 0
        selection.update { $0 += 1 }
        flight.send(
            target.map { target in
                FollowedFlight(
                    name: target.name,
                    startDate: target.startDate,
                    status: track?.flightStatus ?? .searching,
                    track: track
                )
            }
        )
    }

    private func store() async throws {
        try await database.write { [target] in try $0.setValue(target, for: Self.storageKey) }
    }

    /// Stores what has changed while the flight was followed.
    private func storeProgress() async {
        do {
            try await store()
        } catch {
            environment.logError("The followed flight cannot be stored: \(error)")
        }
    }

    /// Continues with the flight of the last launch.
    ///
    /// - Returns: `false` if it is still unknown whether there is one, because the database is not available.
    @discardableResult
    package func load() async -> Bool {
        guard !isTargetKnown else { return true }
        do {
            let stored = try await database.read { try $0.value(Target.self, for: Self.storageKey) }
            // The user can have chosen a flight in the meantime.
            if !isTargetKnown { start(stored) }
        } catch {
            environment.logError("The followed flight cannot be loaded: \(error)")
        }
        return isTargetKnown
    }

    // MARK: Following

    /// Keeps the flight up to date until the task is cancelled.
    func run() async {
        while !Task.isCancelled {
            let isTargetKnown = await load()
            let (selection, connection) = (selection.revision.number, feeds.connections.revision.number)
            let delay = isTargetKnown ? await update() : Self.retryInterval
            await environment.waitForChange(
                of: self.selection,
                after: selection,
                or: feeds.connections,
                after: connection,
                timeout: delay
            )
        }
    }

    /// Updates the flight once, while the app is in the background.
    package func refresh() async { if await load() { await update() } }

    /// Asks the servers once. Returns the time until the next update.
    @discardableResult
    private func update() async -> Seconds {
        guard let target, var flight = flight.value else { return 3600 }
        guard environment.clock.date.timeIntervalSince(target.startDate) < Self.maximumDuration else {
            start(nil)
            await storeProgress()
            return 0
        }
        let selection = selection.value
        let isConnected = await loadTraffic(around: target)
        guard self.selection.value == selection, !Task.isCancelled else { return 0 }

        let now = environment.clock.now
        var delay = Self.interval
        var isNewPosition = false
        if let track = currentTrack(of: target) {
            failureCount = 0
            isNewPosition = track.timestamp != flight.track?.timestamp
            if let identifier = target.identifier(of: track) ?? (target.identifiers.isEmpty ? track.identifier : nil) {
                self.target?.identifiers = [identifier]
            }
            flight.name = self.target?.name ?? flight.name
            flight.status = track.flightStatus
            flight.track = track
            flight.scene = SkyScene(
                of: tracks.snapshot,
                in: Self.area(around: track, at: now),
                at: now,
                includesGroundTraffic: track.altitude.isGround,
                previous: flight.scene
            )
            // Without a new position, the scene no longer contains an aircraft that has landed.
            if isNewPosition {
                flight.landing = landing(of: flight, at: now)
                self.target?.address = track.address
                if case .feet = track.altitude { self.target?.hasDeparted = true }
            }
        } else if isConnected {
            failureCount += 1
            flight.status = .notReceived
            // An aircraft over an ocean is not received for hours.
            delay = min(300, 30 * exp2(Double(failureCount)))
        } else {
            flight.status = .noConnection
            delay = Self.retryInterval
        }
        if isConnected, flight.status != .airborne, let date = target.latestLandingDate, environment.clock.date > date {
            let hasBeenSeen = flight.landing != nil || flight.track?.altitude.isGround == true
            flight.status = hasBeenSeen ? .landed : .presumablyLanded
            self.target = nil
        }
        self.flight.send(flight)
        if isNewPosition { await updateLatestLandingDate(of: flight) }
        if self.target != target { await storeProgress() }
        return delay
    }

    /// Returns where the flight will land or has landed.
    private func landing(of flight: FollowedFlight, at time: Timestamp) -> PredictedLanding? {
        guard let track = flight.track else { return nil }
        if let landing = flight.scene?.landings.first(where: { $0.id == track.address }) { return landing }
        // Behind the threshold, there is no prediction any more, but it takes a while until the aircraft is on the ground and
        // says so. If it climbs, it goes around.
        guard let last = flight.landing,
            track.altitude.isGround || (-90...20).contains(last.time - time) && track.verticalRate < 300
        else { return nil }
        // It can be on the ground earlier than predicted.
        let landingTime = track.altitude.isGround ? min(last.time, time) : last.time
        return PredictedLanding(track: track, runway: last.runway, time: landingTime)
    }

    /// Returns whether a server has responded. Otherwise, the flight continues as predicted.
    private func loadTraffic(around target: Target) async -> Bool {
        do {
            if let track = currentTrack(of: target) {
                // The scan of the area includes the flight.
                let area = Self.area(around: track, at: environment.clock.now)
                let query = FeedQuery.around(CoarseCoordinate(area.center), radius: Int(area.radius))
                await tracks.ingest(try await feeds.scan(query, priority: .routine))
            } else {
                let isUserWaiting = flight.value?.status == .searching
                for query in target.queries {
                    let scan = try await feeds.find(query, priority: isUserWaiting ? .immediate : .routine)
                    await tracks.ingest(scan)
                    if !scan.reports.isEmpty { break }
                }
            }
            return true
        } catch {
            return false
        }
    }

    private func updateLatestLandingDate(of flight: FollowedFlight) async {
        let selection = selection.value
        guard let track = flight.track, let date = await latestLandingDate(of: flight, track),
            self.selection.value == selection
        else { return }
        // Small changes are not worth storing.
        if abs(date.timeIntervalSince(target?.latestLandingDate ?? .distantPast)) > 60 {
            target?.latestLandingDate = date
        }
    }

    private func latestLandingDate(of flight: FollowedFlight, _ track: Track) async -> Date? {
        let clock = environment.clock
        if let landing = flight.landing { return clock.date(of: landing.time + 600) }
        if track.altitude.isGround {
            guard let target, target.hasDeparted else { return nil }
            return min(target.latestLandingDate ?? .distantFuture, clock.date + 600)
        }
        let route = await route(of: track.callsign)
        guard let arrivalTime = route?.currentLeg(of: track, at: clock.now)?.arrivalTime else { return nil }
        // The longer the rest of the flight, the more the wind and detours matter. There can also be a queue at the airport.
        return clock.date(of: arrivalTime + 900 + 0.2 * (arrivalTime - clock.now))
    }

    private func route(of callsign: ShortCode) async -> FlightRoute? {
        if let route, route.callsign == callsign { return route.route }
        do {
            let route = try await routes.route(of: callsign)
            self.route = (callsign, route)
            return route
        } catch {
            // The next update tries again.
            return nil
        }
    }

    /// Returns the track of the flight if it is received at the moment.
    private func currentTrack(of target: Target) -> Track? {
        let tracks = tracks.snapshot.tracks
        let now = environment.clock.now
        if let address = target.address, let track = tracks[address], target.matches(track) {
            return track.isCurrent(at: now) ? track : nil
        }
        let candidates = tracks.values.filter { $0.isCurrent(at: now) && target.matches($0) }
        return target.identifiers.lazy.compactMap { identifier in
            candidates.filter { target.identifier(of: $0) == identifier }.min { $0.address < $1.address }
        }.first
    }

    /// The faster the flight, the larger the area and the further its center is ahead, so that the flight crosses it from one
    /// side to the other.
    private static func area(around track: Track, at time: Timestamp) -> CoverageArea {
        let speed = track.altitude.isGround ? 0 : track.groundSpeed
        let radius = max(25, (speed / 38).rounded() * 5)
        let lead = min(radius * 0.36, speed / 24)
        let heading = (track.heading ?? 0) * radiansPerDegree
        let center = LocalProjection(center: track.position(at: time))
            .coordinate(of: LocalPoint(x: sin(heading) * lead, y: cos(heading) * lead))
        return CoverageArea(center: center, radius: radius)
    }
}

extension Track {
    fileprivate var flightStatus: FollowedFlight.Status { altitude.isGround ? .onGround : .airborne }
}

extension Track {
    /// The callsign, or the registration if there is none. `nil` if the aircraft sends neither.
    fileprivate var identifier: ShortCode? {
        let identifier = callsign.isEmpty ? registration : callsign
        return identifier.isEmpty ? nil : identifier
    }
}
