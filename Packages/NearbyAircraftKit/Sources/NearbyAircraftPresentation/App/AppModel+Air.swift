import Foundation
import NearbyAircraftCore

extension AppModel {
    /// Returns `nil` while too few aircraft have measured the air.
    public func upperAirDrawing(at time: Timestamp, _ texts: (UpperAir) -> UpperAirDrawing.Texts) -> UpperAirDrawing? {
        guard let air = upperAir.value, let location = core.ownLocation else { return nil }
        let flights = ownScene?.nearbyFlights(at: time) ?? []
        return UpperAirDrawing(
            of: air,
            traffic: flights.compactMap(\.altitude.feet),
            highlighted: flights.first { $0.id == closestAircraft }?.altitude.feet,
            isNorthern: location.latitude > 0,
            texts(air)
        )
    }
}
