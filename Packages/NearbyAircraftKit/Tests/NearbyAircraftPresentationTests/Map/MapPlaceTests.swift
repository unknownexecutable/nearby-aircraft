import Foundation
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

@Suite("Places on the map")
struct MapPlaceTests {
    private let losAngeles = Coordinate(clampingLatitude: 34.05, longitude: -118.24)

    @Test("are the airports and cities on the screen, without duplicates")
    func areOnScreen() throws {
        let viewport = MapViewport(around: losAngeles, radius: 30, size: CGSize(width: 400, height: 800))
        let background = MapBackground(for: viewport)
        var baseMap = BaseMap(center: losAngeles, radius: 25)
        baseMap.towns = ["Los Angeles", "Burbank"].map { BaseMap.Town(name: $0, coordinate: losAngeles) }

        let places = viewport.places(on: background, baseMap)
        #expect(places.first?.airport?.iata == "LAX")
        #expect(places.count { $0.name == "Los Angeles" } == 1)
        #expect(places.contains { $0.name == "Burbank" })
        let screen = CGRect(origin: .zero, size: viewport.size)
        #expect(places.allSatisfy { screen.contains($0.position) })

        let zoomed = viewport.zoomed(by: 4, at: .zero)
        #expect(zoomed.places(on: background).count < places.count)
    }

    @Test("can be tapped, even if the finger is not exactly on them")
    func findsTappedAirport() throws {
        let viewport = MapViewport(around: losAngeles, radius: 30, size: CGSize(width: 400, height: 800))
        let places = viewport.places(on: MapBackground(for: viewport))
        let airport = try #require(places.first { $0.airport?.iata == "LAX" })
        let tap = CGPoint(x: airport.position.x + 8, y: airport.position.y - 5)
        #expect(places.airport(at: tap)?.iata == "LAX")
        #expect(places.airport(at: CGPoint(x: -100, y: 0)) == nil)
    }
}
