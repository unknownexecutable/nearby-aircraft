import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

@Suite("Light of the day")
struct DayLightTests {
    private static let pacificTime = TimeZone(secondsFromGMT: -8 * 3600) ?? .gmt
    /// December 31, 2026, 12:00 in California.
    private static let winter = Date(timeIntervalSince1970: 1_798_747_200)
    private static let summer = winter - 193 * 86_400

    private func light(_ date: Date, at location: Coordinate = .sanFrancisco) -> DayLight {
        DayLight(on: date, at: location, in: Self.pacificTime)
    }

    @Test("knows when the sun rises and sets")
    func findsSunrise() throws {
        let day = light(Self.winter)
        let (sunrise, sunset) = (try #require(day.sunrise), try #require(day.sunset))
        // In San Francisco at 7:25 and 17:01.
        #expect(abs(sunrise.timeIntervalSince(Self.winter - 275 * 60)) < 180)
        #expect(abs(sunset.timeIntervalSince(Self.winter + 301 * 60)) < 180)
        #expect(abs(day.sunElevation(at: sunrise) + 0.833) < 0.01)
    }

    @Test("is longer in summer")
    func followsSeasons() throws {
        func duration(_ day: DayLight) throws -> TimeInterval {
            try #require(day.sunset).timeIntervalSince(try #require(day.sunrise))
        }
        #expect(try duration(light(Self.summer)) > 1.4 * duration(light(Self.winter)))
    }

    @Test("has no sunrise in the polar night")
    func survivesPolarNight() throws {
        let day = light(Self.winter, at: try #require(Coordinate(latitude: 78, longitude: 16)))
        #expect(day.sunrise == nil)
        #expect(day.sunset == nil)
        #expect(day.colors.count == 97)
    }

    @Test("converts between the time and the part of the day")
    func convertsTimes() {
        let day = light(Self.winter)
        #expect(abs(day.part(of: Self.winter) - 0.5) < 1e-9)
        #expect(day.date(at: 0.5) == Self.winter)
        #expect(day.part(of: Self.winter + 5 * 86_400) == 1)
    }

    @Test("knows the colors of a period, also past midnight")
    func hasColorsOfPeriod() throws {
        let day = light(Self.winter)
        // From eight in the evening to ten in the morning.
        let (start, end) = (Self.winter + 8 * 3600, Self.winter + 22 * 3600)
        let colors = day.colors(from: start, to: end)
        let (night, morning) = (try #require(colors.first), try #require(colors.last))
        #expect((night, morning) == (day.light(at: start).horizon, day.light(at: end).horizon))
        #expect(morning.z > 3 * night.z, "The sun is up again.")
        #expect(day.colors(from: start, to: start).allSatisfy { $0 == night })
    }

    @Test("is orange at sunset, blue at noon and full of stars at night")
    func hasColors() {
        let (night, dusk, noon) = (SkyLight(sunElevation: -40), SkyLight(sunElevation: -3), SkyLight(sunElevation: 60))
        #expect(dusk.horizon.x > 2 * dusk.horizon.z)
        #expect(noon.horizon.z > noon.horizon.x)
        #expect((night.starOpacity, noon.starOpacity) == (1, 0))
        #expect(max(night.horizon.x, night.horizon.y, night.horizon.z) < 0.1)
    }

    @Test("changes without a step")
    func blends() {
        for elevation in stride(from: -30.0, to: 60, by: 0.25) {
            let (light, next) = (SkyLight(sunElevation: elevation), SkyLight(sunElevation: elevation + 0.25))
            let difference = next.horizon - light.horizon
            #expect(max(abs(difference.x), abs(difference.y), abs(difference.z)) < 0.04, "\(elevation)")
        }
    }
}
