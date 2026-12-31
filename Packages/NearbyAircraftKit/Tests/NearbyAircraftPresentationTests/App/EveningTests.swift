import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

@Suite("Evening", .onSimulatedPhone)
struct EveningTests {
    /// The simulated day begins at noon.
    private static let evening = Date(timeIntervalSince1970: 1_798_315_200 + 8 * 3600)
    private let phone: SimulatedPhone

    init() throws { phone = try SimulatedPhone() }

    @Test("brings a notification with what is known until then")
    func notifies() throws {
        try phone.run { [phone] in
            phone.app.settings.announcesDay = true
            phone.openApp()
            try await phone.wait(60)
            phone.leaveApp()
            try await phone.wait(5)
            let first = try #require(phone.dayNotification)
            #expect(first.date == Self.evening)
            #expect(first.report.log.aircraftCount > 10)
            #expect(first.report.log.aircraftCount == phone.app.spottedToday.value.aircraftCount)
            #expect(!first.report.types.isEmpty)
            #expect(phone.takeScheduledRefresh())

            phone.device.network.sky = SimulatedSky(count: 120, around: .sanFrancisco, radius: 60, seed: 4)
            await phone.app.refreshInBackground()
            let second = try #require(phone.dayNotification)
            #expect(second.date == Self.evening)
            #expect(second.report.log.aircraftCount > first.report.log.aircraftCount)

            phone.app.settings.announcesDay = false
            try await phone.wait(5)
            #expect(phone.dayNotification == nil)
        }
        #expect(phone.device.errors.value == [])
    }

    @Test("brings nothing if the app was not open before")
    func staysQuiet() throws {
        try phone.run { [phone] in
            phone.app.settings.announcesDay = true
            phone.device.simulation.clock.error = 8 * 3600 + 60
            phone.openApp()
            try await phone.wait(60)
            phone.leaveApp()
            try await phone.wait(5)
            #expect(phone.dayNotification == nil)
        }
    }

    @Test("shows a picture of the day, which begins at midnight")
    func showsPicture() throws {
        try phone.run { [phone] in
            phone.device.simulation.clock.error = 12 * 3600 - 300
            phone.openApp()
            try await phone.wait(290)
            let before = try #require(try await phone.app.core.dailyTraffic())
            #expect(before.duration > 200)
            try await phone.wait(70)
            let after = try #require(try await phone.app.core.dailyTraffic())
            #expect(!after.paths.isEmpty)
            #expect((30...65).contains(after.duration))

            phone.onOpen(.dayPicture, nil)
            #expect(phone.app.page == .dayPicture)
            try await phone.wait(5)
        }
        #expect(phone.device.errors.value == [])
    }
}
