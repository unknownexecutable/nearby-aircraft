import Foundation
import NearbyAircraftDemo
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

/// Unlike the other tests, this one runs with the clock and the threads of the device.
@Suite("Demo")
struct DemoTests {
    private struct TimeoutError: Error {}

    @MainActor
    private func waitUntil(_ condition: () -> Bool) async throws {
        // With all processors busy, the first scan takes a while.
        for _ in 0..<1200 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(100))
        }
        throw TimeoutError()
    }

    @Test("has something for every page")
    @MainActor
    func fillsPages() async throws {
        let picture = Data("picture".utf8)
        let mapServer = SimulatedNetwork(SystemClock(), sky: SimulatedSky(aircraft: []))
        let demo = try await Demo(picture: picture, mapServer: mapServer)
        let model = demo.model
        model.enterForeground()
        model.isSightShown = true
        let sight = Task { await model.sight.run() }
        defer {
            sight.cancel()
            model.enterBackground()
        }
        try await waitUntil { model.sight.aimedAt != nil && model.upperAir.value != nil && model.collection != nil }

        let scene = try #require(model.scene.value)
        #expect(scene.flights.count > 15)
        #expect(!scene.landings.isEmpty)
        let events = try #require(model.nearbyEvents).current.map(\.kind)
        #expect(events.contains(.circling) && events.contains(.formation))
        #expect(!model.dailyTargets.value.isEmpty)
        #expect(model.isDayPictureAvailable)
        let texts = DayPicture.Texts(date: "", counts: [], facts: [])
        #expect(try await model.dayPicture { _, _ in texts } != nil)

        let collection = try #require(model.collection)
        #expect(collection.entries.count > 20)
        #expect(collection.seenCount > 10)
        #expect(collection.streak > 8)
        #expect(model.friends.standings.count == 4)
        #expect(!model.friends.news.isEmpty)
        #expect(model.friends.incomingHandoffs.map(\.sender.name) == ["Mia"])

        #expect(model.alertRules.value.count == 2)
        #expect(model.alerts.value.count > 2)
        #expect(model.followedFlight.value?.status == .airborne)
        let appearance = try #require(demo.activity?.appearance)
        #expect(appearance.date.timeIntervalSinceNow > 300)
        // The handoff says the same as the prediction of the app.
        let handoff = try #require(model.friends.incomingHandoffs.first?.handoff)
        let track = try #require(try await model.core.searchWorldwide(handoff.name).first)
        let view = try #require(await model.core.upcomingView(of: track))
        #expect(abs(model.clock.date(of: view.time).timeIntervalSince(handoff.viewDate)) < 90)
        #expect(abs(signedDegrees(view.position.azimuth - handoff.azimuth)) < 10)

        await model.takePhoto()
        #expect(model.photos.photos.last?.aircraft?.id == model.photos.photos.last?.aimedAt)
        #expect(model.photos.failure == nil)
    }
}
