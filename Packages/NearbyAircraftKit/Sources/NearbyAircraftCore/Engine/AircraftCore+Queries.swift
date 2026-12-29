import Foundation

extension AircraftCore {
    // MARK: Aircraft

    /// Returns a stream that keeps the details of an aircraft up to date as long as somebody reads it.
    public func flightDetails(of address: AircraftAddress) -> AsyncStream<FlightDetails> {
        let loader = FlightDetailsLoader(
            address: address,
            feeds: feeds,
            routes: RouteService(gateway: gateway),
            tracks: trackStore,
            environment: environment
        )
        return environment.stream(of: FlightDetails.self) { await loader.run(onChange: $0) }
    }

    /// The path of an aircraft in the last half hour, with a point every ten seconds.
    package func history(of address: AircraftAddress) async -> [HistoryPoint] { await trackStore.history(of: address) }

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

    /// Loads everything at the same time. Whatever is not available is missing in the result, which is then not complete.
    private func skyConditions(around location: Coordinate) async -> (SkyConditions, isComplete: Bool) {
        async let loadedCloudBase = Self.result { try await self.cloudBase(above: location) }
        async let loadedPass = Self.result { try await self.nextSpaceStationPass(over: location) }
        async let loadedAircraft = Self.result { try await self.nearestMilitaryAircraft(to: location) }
        let (cloudBase, pass, aircraft) = await (loadedCloudBase, loadedPass, loadedAircraft)
        let conditions = SkyConditions(
            location: location,
            cloudBase: cloudBase.value,
            spaceStationPass: pass.value,
            militaryAircraft: aircraft.value
        )
        return (conditions, cloudBase.isLoaded && pass.isLoaded && aircraft.isLoaded)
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

    /// Returns the altitude above sea level of the clouds above a location, or `nil` if there are none that hide aircraft.
    ///
    /// - Throws: ``FeedError/notFound`` if there is no weather station nearby.
    func cloudBase(above location: Coordinate) async throws -> Feet? {
        try await WeatherService(gateway: gateway).cloudBase(above: location)
    }

    /// Returns the next pass of the International Space Station that is visible to the naked eye, or `nil` if there is none
    /// within 10 days.
    package func nextSpaceStationPass(over location: Coordinate) async throws -> SpaceStationPass? {
        try await SpaceStationService(gateway: gateway).nextPass(over: location, after: environment.clock.date)
    }
}
