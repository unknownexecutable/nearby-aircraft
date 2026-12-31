import Foundation
import NearbyAircraftCore

/// A flight as the user sees it in the sky at a point in time.
public struct NearbyFlight: Sendable, Identifiable {
    public let track: Track
    public let distance: NauticalMiles
    public let altitude: Altitude
    public let skyPosition: SkyPosition

    public var id: AircraftAddress { track.address }

    /// Returns `nil` if the aircraft has left the area.
    fileprivate init?(_ flight: Flight, in area: CoverageArea, _ groundElevation: Feet, at time: Timestamp) {
        guard let point = flight.trajectory.point(at: time), point.position.distance <= area.radius else { return nil }
        track = flight.track
        distance = point.position.distance
        altitude = point.altitude
        skyPosition = SkyPosition(of: point, observerAltitude: groundElevation)
    }

    /// - Parameter location: Where the user is.
    func visualContact(from location: Coordinate, at date: Date, in sky: SkyConditions?) -> VisualContact {
        VisualContact(of: track, at: skyPosition, altitude, from: location, on: date, in: sky)
    }
}

extension SkyScene {
    /// Returns the aircraft in the area, the closest one first.
    ///
    /// The order changes only every ten seconds. Otherwise, a row of a list could move away under the finger.
    public func nearbyFlights(at time: Timestamp) -> [NearbyFlight] {
        let elevation = groundElevation
        let sortTime = Timestamp(seconds: (time.seconds / 10).rounded(.down) * 10)
        return flights.compactMap { flight in
            NearbyFlight(flight, in: area, elevation, at: time).map { nearby in
                (flight: nearby, distance: flight.trajectory.point(at: sortTime)?.position.distance ?? nearby.distance)
            }
        }.sorted { $0.distance < $1.distance }.map(\.flight)
    }

    public func nearbyFlight(_ address: AircraftAddress, at time: Timestamp) -> NearbyFlight? {
        self[address].flatMap { NearbyFlight($0, in: area, groundElevation, at: time) }
    }
}
