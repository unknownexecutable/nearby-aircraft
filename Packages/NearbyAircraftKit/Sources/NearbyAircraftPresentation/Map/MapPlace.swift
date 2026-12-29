import Foundation
import NearbyAircraftCore

/// An airport, a city or a town where it appears on the screen.
public struct MapPlace: Sendable {
    public let name: String
    /// `nil` for cities and towns.
    public let airport: Atlas.Airport?
    public let position: CGPoint
}

extension [MapPlace] {
    /// Returns the airport closest to a tap.
    ///
    /// - Parameter tolerance: An airport is only a small dot, which nobody hits exactly.
    public func airport(at point: CGPoint, tolerance: Double = 22) -> Atlas.Airport? {
        func distance(_ place: MapPlace) -> Double { hypot(place.position.x - point.x, place.position.y - point.y) }
        let closest = filter { $0.airport != nil }.min { distance($0) < distance($1) }
        return closest.flatMap { distance($0) <= tolerance ? $0.airport : nil }
    }
}

extension MapViewport {
    /// Returns the places on the screen: first the airports, and then the cities, the most important ones first.
    ///
    /// - Parameter baseMap: Has more towns than the background, but only around the user.
    public func places(on background: MapBackground, _ baseMap: BaseMap? = nil) -> [MapPlace] {
        let airports = background.airports.map { airport in
            MapPlace(name: airport.code.string, airport: airport, position: point(of: airport.coordinate))
        }
        let cities = background.cities.map { MapPlace(name: $0.name, airport: nil, position: point(of: $0.coordinate)) }
        let cityNames = Set(cities.map(\.name))
        let towns = (baseMap?.towns ?? []).filter { !cityNames.contains($0.name) }
            .map { MapPlace(name: $0.name, airport: nil, position: point(of: $0.coordinate)) }
        let screen = CGRect(origin: .zero, size: size)
        return (airports + cities + towns).filter { screen.contains($0.position) }
    }
}
