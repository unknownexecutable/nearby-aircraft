import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

@Suite("Event list")
struct EventListTests {
    private let burbank = Coordinate(clampingLatitude: 34.18, longitude: -118.33)

    private func event(
        _ latitude: Degrees,
        _ longitude: Degrees,
        end: Seconds,
        isOver: Bool = false,
        _ kind: SkyEvent.Kind = .circling
    ) -> SkyEvent {
        SkyEvent(
            id: UUID(),
            kind: kind,
            aircraft: [],
            place: Coordinate(clampingLatitude: latitude, longitude: longitude),
            start: Date(timeIntervalSince1970: 0),
            end: Date(timeIntervalSince1970: end),
            isOver: isOver,
            runway: nil,
            squawk: nil
        )
    }

    @Test("begins with what is going on close to the user, and leaves out the rest of the world")
    func sortsEvents() {
        let far = event(35, -118, end: 100)
        let close = event(34.2, -118.4, end: 90)
        let (earlier, latest) = (event(34.2, -118.4, end: 50, isOver: true), event(34.9, -118, end: 60, isOver: true))
        let list = EventList([far, earlier, close, latest, event(51.5, -0.1, end: 100)], around: burbank)
        #expect(list.current == [close, far])
        #expect(list.past == [latest, earlier])
    }

    @Test("begins with what is important, even if somebody flies in circles closer to the user")
    func sortsByImportance() {
        let circling = event(34.2, -118.4, end: 100)
        let (formation, distress) = (event(34.8, -118, end: 100, .formation), event(35, -118, end: 100, .distress))
        #expect(
            EventList([circling, formation, distress], around: burbank).current == [distress, formation, circling]
        )
    }

    @Test("describes a place by its distance, its direction and the closest city")
    func describesPlaces() {
        let list = EventList([], around: burbank)
        let place = list.place(of: event(33.8, -118.15, end: 0))
        #expect((23...26).contains(place.distance))
        #expect((150...165).contains(place.direction))
        #expect(place.city == "Long Beach")
        #expect(list.place(of: event(30, -130, end: 0)).city == nil)
    }
}
