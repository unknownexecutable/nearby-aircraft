import Foundation

extension AircraftCore {
    // MARK: Aircraft

    /// Returns a stream that keeps the details of an aircraft up to date as long as somebody reads it.
    public func flightDetails(of address: AircraftAddress) -> AsyncStream<FlightDetails> {
        let loader = FlightDetailsLoader(
            address: address,
            feeds: feeds,
            routes: routes,
            tracks: trackStore,
            environment: environment
        )
        return environment.stream(of: FlightDetails.self) { await loader.run(onChange: $0) }
    }

    /// Follows the flight of an aircraft. If it throws, the app only knows the flight until it is terminated.
    package func follow(_ address: AircraftAddress) async throws {
        if let track = trackStore.snapshot[address] {
            try await follower.follow(track)
        } else {
            try await follower.follow(address)
        }
    }

    /// Returns when the user can see an aircraft, or `nil` if it will not come into view within the next 25 minutes.
    package func upcomingView(of track: Track) async -> UpcomingView? {
        guard let location = ownLocation else { return nil }
        let now = environment.clock.now
        var end = now
        // For the next minutes, the scene is more exact.
        if let scene = ownScene, scene[track.address] != nil {
            let views = scene.upcomingViews(after: now) { $0.address == track.address }
            if let view = views.first { return view }
            end = scene.timestamp + SkyScene.validity
        }
        let view = await routes.upcomingView(of: track, from: location, at: now)
        // The two predictions can differ by a minute.
        return view.flatMap { $0.time > end - 60 ? $0 : nil }
    }

    /// The path of an aircraft in the last half hour, with a point every ten seconds.
    package func history(of address: AircraftAddress) async -> [HistoryPoint] { await trackStore.history(of: address) }

    /// Returns the aircraft that the user has most likely heard in the last minute and a half, the loudest one first. `nil` while
    /// it is not known where the user is or what flies there.
    public func heardAircraft() async -> [HeardAircraft]? {
        guard let scene = ownScene else { return nil }
        let now = environment.clock.now
        let observer = (location: scene.area.center, altitude: scene.groundElevation)
        return await trackStore.observedAircraft
            // Farther away, not even a fighter can be heard.
            .filter { $0.track.position.distance(to: observer.location) < 30 }
            .compactMap { $0.loudestMoment(in: now - 90...now, for: observer) }
            .sorted { ($1.level, $0.id) < ($0.level, $1.id) }
    }

    /// Returns the nearest military aircraft within 400 miles, or `nil` if there is none.
    func nearestMilitaryAircraft(to location: Coordinate) async throws -> Track? {
        let scan = try await feeds.scan(.military, priority: .routine)
        let distances = scan.reports.filter { !$0.altitude.isGround && $0.groundSpeed ?? 0 > 40 }.map { report in
            (report: report, distance: location.distance(to: report.position))
        }
        guard let nearest = distances.min(by: { $0.distance < $1.distance }), nearest.distance < 400 else { return nil }
        return Track(nearest.report)
    }

    // MARK: Search

    /// Finds flights, aircraft, airlines, types, airports and cities among everything that is known to the app. It takes some
    /// milliseconds, so it should not run on the main actor.
    package func search(_ text: String) -> [SearchResult] {
        TrafficSearch(
            for: text,
            in: trackStore.snapshot,
            at: environment.clock.now,
            near: observedLocation
        ).results
    }

    /// Asks the servers for a flight or an aircraft anywhere in the world.
    ///
    /// - Parameter text: A flight number, callsign, registration, address or transponder code in any common notation.
    /// - Returns: An empty array if the servers do not know such an aircraft.
    /// - Throws: ``FeedError/unsupportedQuery`` if the text is nothing of that kind, or the error of the servers.
    package func searchWorldwide(_ text: String) async throws -> [Track] {
        let queries = TrafficSearch.worldwideQueries(for: text)
        guard !queries.isEmpty else { throw FeedError.unsupportedQuery }
        for query in queries {
            let scan = try await feeds.find(query, priority: .immediate)
            guard !scan.reports.isEmpty else { continue }
            await trackStore.ingest(scan)
            return scan.reports.compactMap { trackStore.snapshot[$0.address] }
        }
        return []
    }

    // MARK: Sky

    /// Returns a stream that keeps the conditions around the user up to date as long as somebody reads it.
    public func skyConditions() -> AsyncStream<SkyConditions> {
        environment.stream(of: SkyConditions.self) { [self] send in
            var last: (location: Coordinate, connection: Int, expiry: Timestamp)?
            while !Task.isCancelled {
                let (inputs, connection) = (inputs.revision, gateway.connections.revision.number)
                let now = environment.clock.now
                if let location = inputs.value.observedLocation {
                    let isUpToDate = last.map { last in
                        last.location.distance(to: location) < 10 && last.connection == connection && now < last.expiry
                    }
                    if isUpToDate != true {
                        let (conditions, isComplete) = await skyConditions(around: location)
                        send(conditions)
                        last = (location, connection, now + (isComplete ? 300 : 60))
                    }
                }
                await environment.waitForChange(
                    of: self.inputs,
                    after: inputs.number,
                    or: gateway.connections,
                    after: connection,
                    timeout: last.map { $0.expiry - now } ?? 300
                )
            }
        }
    }

    /// Returns a stream with the next pass of the Space Station over the observed place, and after its end the one that follows.
    public func spaceStationForecasts() -> AsyncStream<SpaceStationForecast> {
        environment.stream(of: SpaceStationForecast.self) { [self] send in
            var last: (location: Coordinate, expiry: Timestamp)?
            while !Task.isCancelled {
                let (inputs, now) = (inputs.revision, environment.clock.now)
                var location = inputs.value.observedLocation
                // Until iOS knows where the user is.
                if location == nil { location = await lastKnownLocation() }
                if let location {
                    let isUpToDate = last.map { $0.location.distance(to: location) < 10 && now < $0.expiry }
                    if isUpToDate != true {
                        let forecast = await spaceStationForecast(over: location)
                        send(forecast)
                        last = (location, now + lifetime(of: forecast))
                    }
                } else {
                    send(.unknown)
                }
                await self.inputs.waitForChange(
                    after: inputs.number,
                    timeout: last.map { $0.expiry - now } ?? 10,
                    environment.clock
                )
            }
        }
    }

    private func spaceStationForecast(over location: Coordinate) async -> SpaceStationForecast {
        do {
            return try await nextSpaceStationPass(over: location).map { .pass($0) } ?? .notVisible
        } catch {
            // The next attempt follows after some seconds.
            return .unknown
        }
    }

    private func lifetime(of forecast: SpaceStationForecast) -> Seconds {
        switch forecast {
        // With a newer orbit, the times change a little. After the end, the page still says for a moment that it is over.
        case .pass(let pass): min(3600, max(0, pass.end.date.timeIntervalSince(environment.clock.date)) + 30)
        case .notVisible: 3600
        case .unknown: 10
        }
    }

    /// Loads everything at the same time. Whatever is not available is missing in the result, which is then not complete.
    private func skyConditions(around location: Coordinate) async -> (SkyConditions, isComplete: Bool) {
        async let loadedWeather = Self.result { try await self.weather(near: location) }
        async let loadedPass = Self.result { try await self.nextSpaceStationPass(over: location) }
        async let loadedAircraft = Self.result { try await self.nearestMilitaryAircraft(to: location) }
        let (weather, pass, aircraft) = await (loadedWeather, loadedPass, loadedAircraft)
        let conditions = SkyConditions(
            location: location,
            isWeatherKnown: weather.value != nil,
            cloudBase: weather.value?.cloudBase,
            visibility: weather.value.flatMap { weather in
                // Weather reports contain statute miles.
                weather.isVisibilityMinimum ? nil : weather.visibility.map { $0 / 1.151 }
            },
            spaceStationPass: pass.value,
            militaryAircraft: aircraft.value
        )
        return (conditions, weather.isLoaded && pass.isLoaded && aircraft.isLoaded)
    }

    private static func result<Value: Sendable>(
        _ load: @Sendable () async throws -> Value?
    ) async -> (value: Value?, isLoaded: Bool) {
        do {
            return (try await load(), true)
        } catch FeedError.notFound {
            return (nil, true)
        } catch {
            return (nil, false)
        }
    }

    // MARK: Places

    /// Returns a stream that keeps the board of an airport up to date as long as somebody reads it.
    public func airportBoard(of airport: Atlas.Airport) -> AsyncStream<AirportBoard> {
        let loader = AirportBoardLoader(
            airport: airport,
            feeds: feeds,
            weather: WeatherService(gateway: gateway),
            tracks: trackStore,
            environment: environment
        )
        return environment.stream(of: AirportBoard.self) { await loader.run(onChange: $0) }
    }

    /// - Throws: ``FeedError/notFound`` if there is no weather station nearby.
    func weather(near location: Coordinate) async throws -> WeatherReport {
        try await WeatherService(gateway: gateway).report(near: location)
    }

    /// Returns the next pass of the International Space Station that is visible to the naked eye, or `nil` if there is none
    /// within 10 days.
    package func nextSpaceStationPass(over location: Coordinate) async throws -> SpaceStationPass? {
        try await SpaceStationService(gateway: gateway).nextPass(over: location, after: environment.clock.date)
    }
}
