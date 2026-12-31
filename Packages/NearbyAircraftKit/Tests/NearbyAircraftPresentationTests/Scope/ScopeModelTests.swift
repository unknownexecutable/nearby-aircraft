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

    @Test("winds the sky forward when the user turns the beam, and comes back when they let go of it")
    func turnsBeam() throws {
        try phone.run { [phone] in
            phone.openApp()
            try await phone.wait(10)
            let (app, scope) = (phone.app, phone.app.scope)
            let center = try #require(scope.center)
            func point(_ direction: Degrees, distance: Double = 100) -> CGPoint {
                let angle = direction * radiansPerDegree
                return CGPoint(x: center.x + distance * sin(angle), y: center.y - distance * cos(angle))
            }
            @MainActor
            func lead() throws -> Seconds {
                let now = app.clock.now
                return try #require(app.scopeSnapshot(at: now)).time - now
            }
            // Too close to the antenna.
            for direction in stride(from: 0.0, through: 360, by: 20) {
                app.turnBeam(from: point(0, distance: 10), to: point(direction, distance: 10))
            }
            #expect(!scope.isBeamHeld)
            #expect(try lead() == 0)
            scope.letGoOfBeam()

            for direction in stride(from: 90.0, through: 630, by: 20) {
                app.turnBeam(from: point(90), to: point(direction))
            }
            #expect(scope.isBeamHeld)
            #expect(abs(scope.turnCount - 1.5) < 1e-6)
            #expect(abs(try lead() - 90) < 1e-6)
            // The map has covered the radar, and iOS has not said that the finger is gone.
            let run = Task { await scope.run() }
            try await phone.wait(0.5)
            #expect(!scope.isBeamHeld)
            #expect(try lead() == 0)
            run.cancel()
            for direction in stride(from: 90.0, through: 630, by: 20) {
                app.turnBeam(from: point(90), to: point(direction))
            }
            #expect(app.settings.hasTurnedBeam)
            #expect(!app.showsBeamHint)

            // The first of two fingers for a pinch.
            scope.letGoOfBeam(isFingerLifted: false)
            app.turnBeam(from: point(90), to: point(300))
            #expect(!scope.isBeamHeld)
            try await phone.wait(2)
            #expect(try lead() == 0)
            let snapshot = try #require(app.scopeSnapshot(at: app.clock.now))
            #expect(snapshot.turn == nil)
        }
    }

    @Test("knows its parts before it has anything to show, so that the buttons do not jump")
    func knowsLayoutEarly() throws {
        let phone = try SimulatedPhone(location: .unknown)
        try phone.run {
            phone.openApp()
            let scope = phone.app.scope
            scope.resize(to: ScopeLayout.Screen(size: CGSize(width: 440, height: 956), topInset: 62, bottomInset: 83))
            #expect(!scope.isReady)
            #expect(scope.lowerAreaHeight > 200)
            #expect(scope.captionsHeight > 62)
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
