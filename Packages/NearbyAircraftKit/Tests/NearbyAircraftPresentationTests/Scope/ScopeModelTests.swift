import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

@Suite("Scope model", .onSimulatedPhone)
struct ScopeModelTests {
    private let phone: SimulatedPhone

    init() throws { phone = try SimulatedPhone() }

    @Test("shows the traffic as soon as the location is known")
    func becomesReady() throws {
        try phone.run { [phone] in
            #expect(!phone.app.scope.isReady)
            #expect(phone.app.scopeSnapshot(at: phone.app.clock.now) == nil)
            phone.openApp()
            try await phone.wait(10)
            let snapshot = try #require(phone.app.scopeSnapshot(at: phone.app.clock.now))
            #expect(snapshot.background.contents.location == .sanFrancisco)
            #expect(snapshot.background.placeName == "San Francisco")
            #expect(try #require(snapshot.scene).flights.count > 3)
            #expect(snapshot.highlighted == phone.app.closestAircraft)
        }
    }

    @Test("changes the range like a switch, up to the radius around the user")
    func switchesRange() throws {
        try phone.run { [phone] in
            phone.openApp()
            try await phone.wait(10)
            let scope = phone.app.scope
            #expect(scope.range == 25)
            scope.zoomOut()
            #expect(scope.range == 25)
            for range in [10.0, 5, 2, 2] {
                scope.zoomIn()
                #expect(scope.range == range)
            }
            scope.zoomOut()
            #expect(scope.range == 5)
            try await phone.wait(1)
            let snapshot = try #require(phone.app.scopeSnapshot(at: phone.app.clock.now))
            #expect(snapshot.background.layout.viewport.range == 5)

            phone.app.settings.core.radius = 40
            #expect(scope.range == 40)
            scope.zoomOut()
            #expect(scope.range == 40)
        }
    }

    @Test("follows the units, the location and the size of the screen")
    func updatesBackground() throws {
        try phone.run { [phone] in
            phone.openApp()
            try await phone.wait(10)
            let scope = phone.app.scope
            phone.app.settings.units = .metric
            try await phone.wait(1)
            #expect(scope.background?.contents.units == .metric)

            let screen = ScopeLayout.Screen(size: CGSize(width: 874, height: 402), topInset: 20, bottomInset: 20)
            scope.resize(to: screen)
            try await phone.wait(1)
            #expect(scope.background?.layout == ScopeLayout(screen, range: 25))

            let oakland = Coordinate(clampingLatitude: 37.8, longitude: -122.27)
            phone.location = .known(oakland)
            try await phone.wait(20)
            #expect(try #require(scope.background).contents.location.distance(to: oakland) < 1)
        }
    }

    @Test("opens the page of an aircraft that the user taps")
    func opensAircraft() throws {
        try phone.run { [phone] in
            phone.openApp()
            try await phone.wait(10)
            var frame: ScopeFrame?
            for _ in 0..<60 {
                let snapshot = try #require(phone.app.scopeSnapshot(at: phone.app.clock.now))
                frame = phone.app.scope.renderer.frame(of: snapshot)
                try await phone.wait(0.1)
            }
            let target = try #require(frame?.targets.first)
            phone.app.openAircraftOnScope(at: target.position)
            #expect(phone.app.page == .aircraft(target.id))
        }
    }
}
