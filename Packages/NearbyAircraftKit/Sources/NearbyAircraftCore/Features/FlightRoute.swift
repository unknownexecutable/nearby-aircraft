import Foundation

/// The scheduled route of a flight, which can have intermediate stops.
public struct FlightRoute: Sendable, Equatable {
    /// At least two, in the order of the flight.
    package let stops: [Atlas.Airport]

    init?(_ stops: [Atlas.Airport]) {
        guard stops.count > 1 else { return nil }
        self.stops = stops
    }

    /// The part of a route between two stops, and the progress of an aircraft on it.
    public struct Leg: Sendable, Equatable {
        public let origin: Atlas.Airport
        public let destination: Atlas.Airport
        let flownDistance: NauticalMiles
        public let remainingDistance: NauticalMiles
        /// `nil` if it cannot be estimated.
        public let arrivalTime: Timestamp?

        /// From 0 to 1.
        public var progress: Double { flownDistance / max(1, flownDistance + remainingDistance) }
    }

    /// Returns the leg that an aircraft is flying, or `nil` if it cannot be on this route.
    ///
    /// Volunteers collect the routes, and airlines reuse callsigns. A route is therefore only accepted if the aircraft is
    /// close to it and flies in the right direction.
    func currentLeg(of track: Track, at time: Timestamp) -> Leg? {
        let position = track.position(at: time)
        var best: (leg: Leg, cost: Double)?
        for (origin, destination) in zip(stops, stops.dropFirst()) {
            let directDistance = origin.coordinate.distance(to: destination.coordinate)
            let flownDistance = origin.coordinate.distance(to: position)
            let remainingDistance = position.distance(to: destination.coordinate)
            guard directDistance > 1 else { continue }
            // Between Europe and East Asia, most airlines have to fly around Russia.
            let isLong = directDistance > 3000
            // All positions with the same detour are on an ellipse around the two airports.
            let detour = flownDistance + remainingDistance - directDistance
            guard detour <= max(60, directDistance * (isLong ? 0.45 : 0.15)) else { continue }

            // Close to an airport, aircraft fly in any direction. In between, they roughly head for the destination.
            var headingError = 0.0
            if let heading = track.heading, !track.altitude.isGround, remainingDistance > 40, flownDistance > 40 {
                headingError = abs(signedDegrees(position.bearing(to: destination.coordinate) - heading))
                guard headingError < (isLong ? 110 : 80) else { continue }
            }
            let cost = detour + headingError * directDistance / 400
            guard cost < best?.cost ?? .infinity else { continue }
            let leg = Leg(
                origin: origin,
                destination: destination,
                flownDistance: flownDistance,
                remainingDistance: remainingDistance,
                arrivalTime: Self.estimatedTime(for: remainingDistance, track).map { time + $0 }
            )
            best = (leg, cost)
        }
        return best?.leg
    }

    /// An aircraft that is still climbing will become faster, and the last 100 miles are flown at a reduced speed.
    private static func estimatedTime(for distance: NauticalMiles, _ track: Track) -> Seconds? {
        guard !track.altitude.isGround, track.groundSpeed >= 60 else { return nil }
        var cruiseSpeed = track.groundSpeed
        if track.verticalRate > 300, distance > 150 {
            if track.airframe.isJet { cruiseSpeed = max(cruiseSpeed, 440) }
            if track.airframe == .propellerAirliner { cruiseSpeed = max(cruiseSpeed, 280) }
        }
        let approachDistance = min(distance, 100)
        let approachSpeed = min(cruiseSpeed, track.airframe.isJet ? 270 : 220)
        return ((distance - approachDistance) / cruiseSpeed + approachDistance / approachSpeed) * 3600
    }
}

/// The routes of airline flights, which the users of Virtual Radar Server have collected.
struct RouteService: Sendable {
    let gateway: RequestGateway

    private static let policy = RequestPolicy(server: "vrs-standing-data.adsb.lol", minimumInterval: 0.5, timeout: 5)

    private struct StandingData: Decodable {
        /// Such as `KLAX-KSFO`.
        let airportCodes: String

        enum CodingKeys: String, CodingKey { case airportCodes = "airport_codes" }
    }

    /// Returns `nil` if there is no route for the callsign.
    func route(of callsign: ShortCode) async throws -> FlightRoute? {
        // Private flights have no schedule.
        guard callsign.isAirlineCallsign,
            let url = URL(string: "https://vrs-standing-data.adsb.lol/routes/\(callsign.prefix(2))/\(callsign).json")
        else { return nil }
        do {
            let data = try await gateway.fetch(
                url,
                from: Self.policy,
                priority: .immediate,
                maximumAge: 7 * 86_400,
                staleIfError: 60 * 86_400
            ) { try JSONDecoder().decode(StandingData.self, from: $0) }
            let codes = data.airportCodes.split(separator: "-")
            let airports = codes.compactMap { Atlas.bundled.airport(ShortCode($0)) }
            // Without one of the airports, two others that have no direct flight would seem to be connected.
            return airports.count == codes.count ? FlightRoute(airports) : nil
        } catch FeedError.notFound {
            return nil
        }
    }
}
