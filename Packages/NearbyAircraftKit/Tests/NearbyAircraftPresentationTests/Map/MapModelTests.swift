import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

@Suite("Map", .onSimulatedPhone)
struct MapModelTests {
    private let phone: SimulatedPhone
    private static let oakland = Coordinate(clampingLatitude: 37.8, longitude: -122.27)

    init() throws { phone = try SimulatedPhone() }

    /// Whether the traffic belongs to the place that the map shows.
    @MainActor
    private func isCovered(_ map: MapModel) -> Bool {
        let area = map.picture.value?.request.viewport.boundingBox(expandedBy: 0.2)
        return area?.contains(phone.mapSnapshot.viewport.boundingBox) ?? false
    }

    // MARK: Destinations

    @Test("stays around the user until they move it, and returns on request")
    func followsUser() throws {
        try phone.withMap { [phone] map in
            #expect(map.viewport.center == .sanFrancisco)
            phone.location = .known(Self.oakland)
            try await phone.wait(1)
            #expect(map.viewport.center.distance(to: Self.oakland) < 0.01)

            map.pan(by: CGSize(width: -200, height: 0))
            let center = map.viewport.center
            phone.location = .known(.sanFrancisco)
            try await phone.wait(1)
            #expect(map.viewport.center == center)

            #expect(phone.app.showUserOnMap(isAnimated: true))
            #expect(phone.mapSnapshot.viewport.center.distance(to: center) < 0.1)
            try await phone.wait(5)
            #expect(phone.mapSnapshot.viewport.center.distance(to: .sanFrancisco) < 0.01)
            phone.location = .known(Self.oakland)
            try await phone.wait(1)
            #expect(map.viewport.center.distance(to: Self.oakland) < 0.01)
        }
    }

    @Test("stays where a finger stops it on the way to the user")
    func stopsOnTheWay() throws {
        try phone.withMap { [phone] map in
            map.show(Coordinate(clampingLatitude: 40, longitude: -120), isAnimated: false)
            #expect(phone.app.showUserOnMap(isAnimated: true))
            try await phone.wait(0.3)
            map.stop()
            let center = map.viewport.center
            phone.location = .known(Self.oakland)
            try await phone.wait(1)
            #expect(map.viewport.center == center)
            #expect(isCovered(map))
        }
    }

    @Test("goes to the user as soon as the location is known, if they have asked for it earlier")
    func waitsForLocation() throws {
        let phone = try SimulatedPhone(location: .unknown)
        try phone.run {
            phone.app.showMap()
            phone.openApp()
            phone.app.map.show(Self.oakland, radius: 5, isAnimated: false)
            try await phone.wait(2)
            #expect(phone.app.showUserOnMap(isAnimated: false))
            #expect(phone.app.map.viewport.center == Self.oakland)
            phone.location = .known(.sanFrancisco)
            try await phone.wait(1)
            #expect(phone.app.map.viewport.center == .sanFrancisco)
        }
    }

    @Test("shows the whole world, without a flight across it, if the user withdraws the permission for their location")
    func showsWorld() throws {
        try phone.withMap { [phone] map in
            phone.location = .denied
            try await phone.wait(0.1)
            let viewport = phone.mapSnapshot.viewport
            #expect(viewport == map.viewport)
            #expect(viewport.boundingBox.north - viewport.boundingBox.south > 150)
        }
    }

    @Test("does not move with every step of the user")
    func ignoresSteps() throws {
        try phone.withMap { [phone] map in
            phone.location = .known(Coordinate(clampingLatitude: 37.772, longitude: -122.42))
            try await phone.wait(0.1)
            #expect(phone.app.scene.value?.area.center != .sanFrancisco)
            #expect(map.viewport.center == .sanFrancisco)
            #expect(map.frameInterval != nil)
        }
    }

    @Test("shows a place that is chosen before the map is on the screen")
    func remembersPlace() throws {
        try phone.run { [phone] in
            let airport = try #require(Atlas.bundled.airport("NRT"))
            phone.app.showOnMap(airport)
            phone.openApp()
            try await phone.wait(5)
            #expect(phone.app.map.viewport.center.distance(to: airport.coordinate) < 0.01)
        }
    }

    @Test("glides on after a pan, and stops under a finger")
    func glides() throws {
        try phone.withMap { [phone] map in
            map.endPan(with: CGSize(width: -2000, height: 0))
            try await phone.wait(0.2)
            map.stop()
            let center = phone.mapSnapshot.viewport.center
            #expect(center.longitude > Coordinate.sanFrancisco.longitude)
            try await phone.wait(1)
            #expect(phone.mapSnapshot.viewport.center == center)
            #expect(isCovered(map))
        }
    }

    // MARK: Contents

    @Test("needs no traffic while it is not visible")
    func restsWhileInvisible() throws {
        try phone.withMap { [phone] map in
            #expect(map.picture.value != nil)
            phone.app.tab = .collection
            try await phone.wait(1)
            #expect(map.picture.value == nil)
            phone.app.showMap()
            try await phone.wait(1)
            #expect(map.picture.value != nil)
        }
    }

    @Test("still shows the traffic if it disappears only for a moment")
    func reappears() throws {
        try phone.withMap { [phone] map in
            // SwiftUI cancels the task of a view that disappears, but does not wait for its end.
            phone.app.tab = .collection
            phone.show(nil)
            phone.app.showMap()
            try await phone.wait(5)
            #expect(map.picture.value != nil)
        }
    }

    @Test("has a background up to its edges, also right after a jump")
    func fillsScreen() throws {
        try phone.withMap { [phone] map in
            #expect(phone.mapSnapshot.background != .world)
            map.show(Coordinate(clampingLatitude: 35.7, longitude: 139.7), isAnimated: false)
            #expect(phone.mapSnapshot.background == .world)
            try await phone.wait(0.1)
            let background = phone.mapSnapshot.background
            #expect(background != .world)
            #expect(background.covers(map.viewport))
            #expect(!phone.mapSnapshot.places.isEmpty)
        }
    }

    @Test("shows roads only on a map of a small area")
    func hidesRoads() throws {
        try phone.withMap { map in
            #expect(phone.mapSnapshot.baseMap != nil)
            map.zoom(by: 0.2, around: .zero)
            #expect(phone.mapSnapshot.baseMap == nil)
        }
    }

    @Test("needs the frame rate of the screen only while it moves")
    func savesEnergy() throws {
        try phone.withMap { [phone] map in
            #expect(map.frameInterval != nil)
            map.pan(by: CGSize(width: 10, height: 0))
            #expect(map.frameInterval == nil)
            try await phone.wait(0.2)
            map.pan(by: CGSize(width: 10, height: 0))
            try await phone.wait(0.2)
            #expect(map.frameInterval == nil, "The finger is still on the screen.")
            try await phone.wait(0.2)
            #expect(map.frameInterval != nil)
        }
    }

    @Test("shows an airline from the search instead of the usual filter, until the user removes it")
    func appliesSearchFilter() throws {
        try phone.withMap { [phone] map in
            phone.app.settings.mapFilter.groups = [.military]
            map.searchFilter = MapModel.SearchFilter(try #require(Atlas.bundled.airline(icao: "UAL")))
            try await phone.wait(1)
            let airlines = Set(try #require(map.picture.value).aircraft.map { $0.track.callsign.prefix(3) })
            #expect(airlines == ["UAL"])
            map.searchFilter = nil
            try await phone.wait(1)
            #expect(try #require(map.picture.value).aircraft.allSatisfy { $0.track.isMilitary })
        }
    }

    // MARK: Selection

    @Test("selects the aircraft under a finger, and shows where it has been")
    func selectsAircraft() throws {
        try phone.withMap { [phone] map in
            let symbol = try #require(phone.mapSnapshot.frame?.symbols.last)
            #expect(map.select(at: symbol.position) == nil)
            #expect(map.selection == symbol.id)
            try await phone.wait(60)
            let snapshot = phone.mapSnapshot
            #expect(snapshot.trail.count > 3)
            let end = snapshot.viewport.point(of: try #require(snapshot.trail.last))
            let position = try #require(snapshot.frame?.symbols.first { $0.id == symbol.id }).position
            #expect(hypot(end.x - position.x, end.y - position.y) < 0.5)

            map.select(nil)
            #expect(self.phone.mapSnapshot.trail.isEmpty)
        }
    }

    @Test("finds the airport at a point without an aircraft")
    func findsAirport() throws {
        phone.device.network.sky.aircraft = []
        try phone.withMap { map in
            let place = try #require(phone.mapSnapshot.places.first { $0.airport?.icao == "KSFO" })
            #expect(map.select(at: place.position)?.icao == "KSFO")
            #expect(map.selection == nil)
        }
    }

    @Test("moves with an aircraft that the user keeps in the center, until they move the map")
    func followsAircraft() throws {
        try phone.withMap { [phone] map in
            let flying = try #require(phone.app.scene.value).flights.first { $0.track.groundSpeed > 200 }
            let track = try #require(flying).track
            map.keepCentered(track, isAnimated: false)
            #expect(map.selection == track.address)
            for _ in 0..<5 {
                try await phone.wait(20)
                let snapshot = phone.mapSnapshot
                let position = try #require(snapshot.frame?.symbols.first { $0.id == track.address }).position
                let size = SimulatedPhone.screenSize
                #expect(hypot(position.x - size.width / 2, position.y - size.height / 2) < 0.5)
                #expect(snapshot.background != .world)
            }
            map.pan(by: CGSize(width: 50, height: 0))
            #expect(map.camera.followedAircraft == nil)
            #expect(map.selection == track.address)
        }
    }

    @Test("flies on to a place if the user closes the selection on the way")
    func continuesFlight() throws {
        try phone.withMap { [phone] map in
            let place = Coordinate(clampingLatitude: 40, longitude: -120)
            map.select(.test)
            map.show(place, isAnimated: true)
            try await phone.wait(0.3)
            map.select(nil)
            try await phone.wait(5)
            #expect(map.viewport.center.distance(to: place) < 0.1)
            #expect(phone.mapSnapshot.background.covers(map.viewport))
        }
    }
}
