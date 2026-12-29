import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

/// Does everything that the user, the servers and iOS can do, in random order.
@Suite("Chaos in the app", .onSimulatedPhone)
struct AppChaosTests {
    /// Set `CHAOS_SEEDS` to search for rare mistakes, for example for a whole night.
    private static let seedCount = ProcessInfo.processInfo.environment["CHAOS_SEEDS"].flatMap(UInt64.init) ?? 3

    @Test("it always recovers, and does nothing in the background", arguments: 1...Self.seedCount)
    func survives(seed: UInt64) throws {
        var random = SeededGenerator(seed: seed)
        let phone = try SimulatedPhone(seed: seed)
        for _ in 0..<6 {
            let seed = random.next()
            try phone.run {
                var random = SeededGenerator(seed: seed)
                phone.openApp()
                for _ in 0..<Int.random(in: 1...20, using: &random) {
                    try await act(on: phone, &random)
                    let duration = 60 * pow(Double.random(in: 0...1, using: &random), 4)
                    try await phone.wait(duration)
                    expectDrawableMap(of: phone)
                    // It takes a second until the location is known for the first time.
                    if duration > 2, phone.app.tab == .map { try expectCurrentMap(of: phone) }
                }
            }
            if Double.random(in: 0...1, using: &random) < 0.2 { try phone.killApp() }
            // The user has to leave the app to change the clock.
            let clockError: Seconds = [0, 0, 7200, -86_400].randomElement(using: &random) ?? 0
            let pause = 20_000 * pow(Double.random(in: 0...1, using: &random), 6)
            let actsInBackground = Bool.random(using: &random)
            let seed2 = random.next()
            try phone.run {
                var random = SeededGenerator(seed: seed2)
                try await phone.expectOrderlyExit()
                phone.device.simulation.clock.error = clockError
                if actsInBackground { try await actInBackground(on: phone, &random) }
                try await phone.wait(pause)
            }
        }
        try phone.run { try await expectRecovery(of: phone) }
    }

    @MainActor
    private func expectRecovery(of phone: SimulatedPhone) async throws {
        for server in SimulatedNetwork.Server.allCases { phone.device.network[server] = .normal }
        phone.network.send(NetworkState(isOnline: true, dataUsage: .unrestricted))
        phone.location = .known(.sanFrancisco)
        phone.app.settings = AppSettings()
        phone.app.tab = .map
        phone.show(nil)
        phone.openApp()
        phone.app.map.searchFilter = nil
        phone.app.map.stopPlayback()
        // A server that has refused a request is left alone for up to 15 minutes.
        try await phone.wait(1000)
        #expect(phone.app.showUserOnMap(isAnimated: true))
        try await phone.wait(30)

        guard case .scene(let scene, isUpToDate: true) = phone.app.surroundings else { throw NoTrafficError() }
        #expect(phone.app.clock.now - scene.timestamp < 15)
        #expect(scene.flights.count > 3)
        #expect(phone.app.closestAircraft != nil)
        #expect(phone.app.mapCoverage.value == .complete)
        #expect(try #require(phone.app.map.picture.value).totalCount > 3)
        #expect(phone.app.map.viewport.center.distance(to: .sanFrancisco) < 0.1)
        #expect(phone.app.map.frameInterval != nil)
        #expect(phone.app.map.snapshot(at: phone.app.clock.now).background.covers(phone.app.map.viewport))
        try await phone.expectOrderlyExit()
        // The servers send nonsense, which is worth a message, but nothing else goes wrong.
        let errors = phone.device.errors.value.filter { message in
            !["sent an invalid response", "The next pass", "The refresh in the background"].contains {
                message.contains($0)
            }
        }
        #expect(errors == [])
    }

    private struct NoTrafficError: Error {}

    @MainActor
    private func expectDrawableMap(of phone: SimulatedPhone) {
        let snapshot = phone.app.map.snapshot(at: phone.app.clock.now)
        #expect(snapshot.viewport.milesPerPoint.isFinite)
        #expect(snapshot.background == .world || snapshot.background.contains(snapshot.viewport))
        let points = (snapshot.frame?.symbols.map(\.position) ?? []) + snapshot.trail.map(snapshot.viewport.point)
        #expect(points.allSatisfy { $0.x.isFinite && $0.y.isFinite })
    }

    /// Checks that the traffic belongs to the place and the time that the map shows.
    @MainActor
    private func expectCurrentMap(of phone: SimulatedPhone) throws {
        let map = phone.app.map
        let viewport = map.snapshot(at: phone.app.clock.now).viewport
        guard !map.isMoving, map.camera.followedAircraft == nil else { return }
        if let playback = map.playback {
            #expect(playback.recording.covers(viewport))
            #expect(playback.recording.period.contains(playback.date))
        } else {
            let area = try #require(map.picture.value).request.viewport.boundingBox(expandedBy: 0.3)
            #expect(area.contains(viewport.boundingBox))
        }
    }

    // MARK: Actions

    @MainActor
    private func act(on phone: SimulatedPhone, _ random: inout SeededGenerator) async throws {
        let app = phone.app
        switch Int.random(in: 0..<30, using: &random) {
        case 0...7: moveMap(of: phone, &random)
        case 8...10:
            app.tab = [.map, .nearby, .alerts, .log, .search].randomElement(using: &random) ?? .map
        case 11, 12:
            let aircraft = app.scene.value?.flights.randomElement(using: &random)?.track.address ?? .test
            let airport = Atlas.bundled.airport(["SFO", "OAK", "JFK"].randomElement(using: &random) ?? "SFO")
            phone.show(
                [.aircraft(aircraft), airport.map { .airport($0) }, .settings, nil].randomElement(using: &random) ?? nil
            )
        case 13, 14: changeSettings(of: app, &random)
        case 15: app.search.text = ["KLAX", "san fr", "B738", "SWA", "", "7700"].randomElement(using: &random) ?? ""
        case 16: phone.startTask { await app.search.searchWorldwide() }
        case 17: if let result = app.search.results.randomElement(using: &random) { app.open(result) }
        case 18:
            let flights = app.core.tracks.value.tracks.values.map(\.callsign.string).sorted()
            let flight = flights.randomElement(using: &random) ?? "SWA535"
            phone.startTask { await app.core.follower.follow(flight) }
        case 19: phone.startTask { await app.core.follower.stop() }
        case 20:
            let rule = AlertRule(
                name: "Close",
                filter: TrackFilter(),
                maximumDistance: .random(in: 1...30, using: &random)
            )
            phone.startTask { _ = try? await app.setAlertRule(rule) }
        case 21:
            let rules = app.alertRules.value
            if let rule = rules.randomElement(using: &random) { try await app.core.alerts.removeRule(rule.id) }
        case 22: phone.location = randomLocation(&random)
        case 23, 24:
            let server = SimulatedNetwork.Server.allCases.randomElement(using: &random) ?? .adsbFi
            let behavior = SimulatedNetwork.Behavior.allCases.randomElement(using: &random) ?? .normal
            phone.device.network[server] = behavior
        case 25: for server in SimulatedNetwork.Server.allCases { phone.device.network[server] = .normal }
        case 26:
            let dataUsage = [.unrestricted, .reduced, .minimal].randomElement(using: &random) ?? DataUsage.minimal
            phone.network.send(NetworkState(isOnline: .random(using: &random), dataUsage: dataUsage))
        case 27:
            phone.leaveApp()
            try await phone.wait(.random(in: 0...2, using: &random))
            phone.openApp()
        case 28: try await actInBackground(on: phone, &random)
        default: try await playRecording(on: phone, &random)
        }
    }

    private func randomLocation(_ random: inout SeededGenerator) -> UserLocation {
        if Double.random(in: 0...1, using: &random) < 0.2 { return .denied }
        let latitude = 37.77 + Double.random(in: -0.5...0.5, using: &random)
        let longitude = -122.42 + Double.random(in: -0.5...0.5, using: &random)
        return .known(Coordinate(clampingLatitude: latitude, longitude: longitude))
    }

    @MainActor
    private func moveMap(of phone: SimulatedPhone, _ random: inout SeededGenerator) {
        let (map, size) = (phone.app.map, SimulatedPhone.screenSize)
        let point = CGPoint(
            x: .random(in: 0...size.width, using: &random),
            y: .random(in: 0...size.height, using: &random)
        )
        let vector = CGSize(width: point.x - size.width / 2, height: point.y - size.height / 2)
        let isAnimated = Bool.random(using: &random)
        switch Int.random(in: 0..<9, using: &random) {
        case 0: map.pan(by: vector)
        case 1: map.endPan(with: CGSize(width: vector.width * 10, height: vector.height * 10))
        case 2: map.zoom(by: exp2(.random(in: -3...3, using: &random)), around: point)
        case 3: map.zoomIn(at: point, isAnimated: isAnimated)
        case 4: map.stop()
        case 5: _ = map.select(at: point)
        case 6:
            if let track = phone.app.scene.value?.flights.randomElement(using: &random)?.track {
                map.keepCentered(track, isAnimated: isAnimated)
            }
        case 7: _ = phone.app.showUserOnMap(isAnimated: isAnimated)
        default:
            let place = Coordinate(
                clampingLatitude: .random(in: -89...89, using: &random),
                longitude: .random(in: -180...180, using: &random)
            )
            map.show(place, isAnimated: isAnimated)
        }
    }

    @MainActor
    private func changeSettings(of app: AppModel, _ random: inout SeededGenerator) {
        var settings = app.settings
        settings.core.radius = [5, 10, 25, 50, 100].randomElement(using: &random) ?? 25
        settings.core.includesGroundTraffic = .random(using: &random)
        settings.core.recordedHours = [0, 1, 24].randomElement(using: &random) ?? 24
        settings.mapFilter[includes: AircraftGroup.allCases.randomElement(using: &random) ?? .military].toggle()
        settings.announcesSpaceStation = .random(using: &random)
        settings.core.fixedLocation = Bool.random(using: &random) ? app.map.viewport.center : nil
        app.settings = settings
    }

    /// Lets a widget, Siri or the refresh in the background use the engine, also while the app is open.
    @MainActor
    private func actInBackground(on phone: SimulatedPhone, _ random: inout SeededGenerator) async throws {
        switch Int.random(in: 0..<3, using: &random) {
        case 0: await phone.app.refreshInBackground()
        case 1: _ = await phone.app.findClosestAircraft()
        default:
            let widget = phone.device.makeCore(settings: phone.app.settings.core, location: .unknown)
            let location = phone.location
            _ = await WidgetTimeline.load(with: widget, isLocationDenied: location == .denied) { location }
        }
    }

    @MainActor
    private func playRecording(on phone: SimulatedPhone, _ random: inout SeededGenerator) async throws {
        // The controls are on the map.
        guard phone.app.tab == .map else { return }
        let map = phone.app.map
        if map.playback != nil, Bool.random(using: &random) { return map.stopPlayback() }
        guard let period = try await phone.app.core.recorder.periods().randomElement(using: &random) else { return }
        try await map.play(period.start...period.end)
        map.playback?.speed = PlaybackClock.Speed.allCases.randomElement(using: &random) ?? .normal
        map.playback?.position = .random(in: 0...1, using: &random)
        map.playback?.isPlaying = .random(using: &random)
    }
}
