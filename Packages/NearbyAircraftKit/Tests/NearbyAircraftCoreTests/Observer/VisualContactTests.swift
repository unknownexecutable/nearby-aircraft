import Foundation
import Testing

@testable import NearbyAircraftCore

@Suite("Visual contact")
struct VisualContactTests {
    private func contact(
        _ airframe: Airframe = .narrowbody,
        range: NauticalMiles = 8,
        elevation: Degrees = 40,
        altitude: Feet = 30_000,
        isWeatherKnown: Bool = true,
        cloudBase: Feet? = nil,
        visibility: NauticalMiles? = nil,
        isDark: Bool = false
    ) -> VisualContact {
        let sky = SkyConditions(
            location: .init(clampingLatitude: 0, longitude: 0),
            isWeatherKnown: isWeatherKnown,
            cloudBase: cloudBase,
            visibility: visibility,
            spaceStationPass: nil,
            militaryAircraft: nil
        )
        return VisualContact(
            of: airframe,
            slantRange: range,
            elevation: elevation,
            altitude: altitude,
            in: sky,
            isDark: isDark
        )
    }

    @Test("compares the size with the moon")
    func comparesSize() {
        #expect(abs(contact(.widebody, range: 5.8).size - 0.61) < 0.02, "A large airliner overhead at 35,000 feet")
        #expect(contact(.lightSingle, range: 1).size < contact(.narrowbody, range: 1).size)
    }

    @Test("knows what is in the way")
    func findsObstacles() {
        #expect(contact().obstacle == nil)
        #expect(contact(elevation: 8).obstacle == .horizon)
        #expect(contact(cloudBase: 12_000).obstacle == .clouds)
        #expect(contact(altitude: 9000, cloudBase: 12_000).obstacle == nil)
        #expect(contact(visibility: 5).obstacle == .haze)
        #expect(contact(isWeatherKnown: false).isWeatherKnown == false)
    }

    @Test("ends where the eye does not see the aircraft any more")
    func endsInDistance() {
        for (airframe, distance) in [(Airframe.lightSingle, 5.5), (.narrowbody, 18), (.widebody, 28)] {
            #expect(contact(airframe, range: 0.9 * distance).obstacle == nil, "\(airframe)")
            #expect(contact(airframe, range: 1.3 * distance).obstacle == .distance, "\(airframe)")
        }
    }

    @Test("still sees the lights of a small aircraft in the dark")
    func seesLights() {
        #expect(contact(.lightSingle, range: 20).obstacle == .distance)
        #expect(contact(.lightSingle, range: 20, isDark: true).obstacle == nil)
        #expect(contact(.lightSingle, range: 30, isDark: true).obstacle == .distance)
    }
}
