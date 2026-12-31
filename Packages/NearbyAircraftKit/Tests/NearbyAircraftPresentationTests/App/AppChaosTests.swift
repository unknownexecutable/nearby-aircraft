import Foundation
import NearbyAircraftCapture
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
        let cardCount = Locked(0)
        for _ in 0..<6 {
            let seed = random.next()
            try phone.run {
                var random = SeededGenerator(seed: seed)
                phone.openApp()
                for _ in 0..<Int.random(in: 1...20, using: &random) {
                    let (location, alertCount) = (phone.app.core.ownLocation, phone.notifiedAlerts.count)
                    let (wasVisiting, viewCount) = (phone.app.isVisitingFriend, phone.notifiedViews.count)
                    // An alert can rely on a report that is 70 seconds old, and the lists of a late server are 20 seconds older.
                    let period = trafficPeriod(on: phone, age: 90)
                    let start = phone.device.simulation.environment.clock.now
                    try await act(on: phone, &random)
                    let duration = 60 * pow(Double.random(in: 0...1, using: &random), 4)
                    try await phone.wait(duration)
                    expectDrawableMap(of: phone)
                    let originals = phone.app.photos.photos.compactMap(\.original)
                    #expect(Set(originals).count == originals.count, "No photo is there twice.")
                    if let cards = phone.app.core.collection.contents.value?.cards {
                        #expect(cards.count >= cardCount.value, "The collection never gets smaller.")
                        cardCount.withLock { $0 = cards.count }
                    }
                    if let location, location == phone.app.core.ownLocation, period == trafficPeriod(on: phone) {
                        expectAlerts(
                            phone.notifiedAlerts.dropFirst(alertCount),
                            near: location,
                            since: start,
                            on: phone
                        )
                    }
                    if wasVisiting, phone.app.isVisitingFriend { #expect(phone.notifiedViews.count == viewCount) }
                    // It takes a second until the location is known for the first time.
                    if duration > 2, phone.app.tab == .radar, phone.app.isMapShown { try expectCurrentMap(of: phone) }
                    if duration > 20 {
                        try expectPrivacy(of: phone)
                        try await expectCurrentFlight(on: phone)
                    }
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
        try expectReturnOfCollection(from: phone)
    }

    @MainActor
    private func expectRecovery(of phone: SimulatedPhone) async throws {
        for server in SimulatedNetwork.Server.allCases { phone.device.network[server] = .normal }
        phone.network.send(NetworkState(isOnline: true, dataUsage: .unrestricted))
        phone.savesEnergy.send(false)
        (phone.allowsPhotoLibrary, phone.isPhotoLibraryFull) = (true, false)
        (phone.iCloud.cloud.error, phone.iCloud.cloud.losesResponses) = (nil, false)
        phone.location = .known(.sanFrancisco)
        phone.app.settings = AppSettings()
        phone.onScopeCall(nil)
        phone.app.isSightShown = false
        phone.app.showMap()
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
        try await expectPhotosInLibrary(of: phone)
        #expect(!phone.app.friends.hasJoined || phone.app.friends.failure == nil)
        try expectPrivacy(of: phone)
        try await phone.expectOrderlyExit()
        // The servers send nonsense, which is worth a message, but nothing else goes wrong.
        let expected = [
            "sent an invalid response", "The next pass", "The refresh in the background", "The photo has failed",
            "A photo cannot be saved", "The photo cannot be shown",
        ]
        let errors = phone.device.errors.value.filter { message in !expected.contains { message.contains($0) } }
        #expect(errors == [])
    }

    private struct NoTrafficError: Error {}

    /// Checks that the collection is complete after the user has deleted the app and installed it again.
    private func expectReturnOfCollection(from phone: SimulatedPhone) throws {
        let (user, cloud) = (phone.iCloud.user, phone.iCloud.cloud)
        let newPhone = try SimulatedPhone(sky: SimulatedSky(aircraft: []), user: user, cloud: cloud)
        let copies = Locked<[CollectionCopy]>([])
        for phone in [phone, newPhone] {
            try phone.run {
                if phone === newPhone { phone.openApp() }
                try await phone.wait(5)
                let copy = try await phone.app.core.collectionCopy()
                copies.withLock { $0.append(copy) }
            }
        }
        // What the user has taken back can return, if their other iPhone still has it.
        let (old, new) = (copies.value[0], copies.value[1])
        for (type, contact) in old.firstContacts {
            #expect(try #require(new.firstContacts[type]).date <= contact.date)
        }
        for (type, contact) in old.firstSightings {
            #expect(try #require(new.firstSightings[type]).date <= contact.date)
        }
        #expect(Set(new.airlines.keys).isSuperset(of: old.airlines.keys))
        #expect(Set(new.countries.keys).isSuperset(of: old.countries.keys))
        #expect(new.sightingDays.isSuperset(of: old.sightingDays))
        #expect(old.targets.allSatisfy { day, targets in new.targets[day]?.isSuperset(of: targets) == true })
        #expect(old.handoffCounts.allSatisfy { day, count in new.handoffCounts[day] ?? 0 >= count })
    }

    /// Checks that no photo has been lost, whatever has happened to the app, the library and the permission.
    @MainActor
    private func expectPhotosInLibrary(of phone: SimulatedPhone) async throws {
        #expect(phone.lockedFolders.isEmpty)
        #expect(try await phone.app.core.pictures.pictures().isEmpty)
        let library = Set(phone.photoLibrary)
        #expect(library.isSuperset(of: Set(phone.lockedPictures).subtracting(phone.deletedPictures)))
        // The app can end just after the library has accepted a photo. Then it adds the photo again.
        #expect(phone.photoLibrary.count - library.count <= phone.killedProcesses.count)
    }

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

    /// Between two periods, all simulated aircraft return to their start, which can be far away.
    ///
    /// - Parameter age: How long ago the period is wanted.
    @MainActor
    private func trafficPeriod(on phone: SimulatedPhone, age: Seconds = 0) -> Int {
        let date = phone.device.simulation.clock.trueDate - age
        return Int((date.timeIntervalSince1970 + 1) / SimulatedSky.period)
    }

    /// Checks that the user is only told about aircraft near them, also while the app shows the sky above a friend.
    @MainActor
    private func expectAlerts(
        _ alerts: some Sequence<AircraftAlert>,
        near location: Coordinate,
        since start: Timestamp,
        on phone: SimulatedPhone
    ) {
        // The largest distance of a rule, and what an aircraft can have flown since then.
        let maximumDistance = 30 + 15 * max(1, (phone.device.simulation.environment.clock.now - start) / 60)
        for alert in alerts {
            guard let track = phone.app.core.tracks.value[alert.address] else { continue }
            #expect(track.position.distance(to: location) < maximumDistance)
        }
    }

    /// Checks that only the flight that the user follows is shown outside of the app.
    @MainActor
    private func expectCurrentFlight(on phone: SimulatedPhone) async throws {
        // Before the app shows another flight, it asks for its route, and the server can be slow.
        for _ in 0..<3 where !isFlightCurrent(on: phone) { try await phone.wait(20) }
        #expect(isFlightCurrent(on: phone))
    }

    @MainActor
    private func isFlightCurrent(on phone: SimulatedPhone) -> Bool {
        let flight = phone.app.core.follower.flight.value
        guard phone.lookUpNotification.map({ $0.flight == flight?.name }) ?? true else { return false }
        if let address = flight?.track?.address { return phone.activities.keys.allSatisfy { $0 == address } }
        // After a launch, the last activity remains until the flight has been found again.
        return phone.activities.count <= (flight == nil ? 0 : 1)
    }

    // MARK: Actions

    @MainActor
    private func act(on phone: SimulatedPhone, _ random: inout SeededGenerator) async throws {
        let app = phone.app
        switch Int.random(in: 0..<49, using: &random) {
        case 0...7: moveMap(of: phone, &random)
        case 8...10:
            app.tab = [.radar, .today, .collection, .search].randomElement(using: &random) ?? .radar
            app.isMapShown = Bool.random(using: &random)
        case 11, 12:
            let aircraft = app.scene.value?.flights.randomElement(using: &random)?.track.address ?? .test
            let airport = Atlas.bundled.airport(["SFO", "OAK", "JFK"].randomElement(using: &random) ?? "SFO")
            let pages: [AppModel.Page?] = [
                .aircraft(aircraft), airport.map { .airport($0) }, .photos, .invitation, .settings, nil,
            ]
            phone.show(pages.randomElement(using: &random) ?? nil)
        case 13, 14: changeSettings(of: app, &random)
        case 15: app.search.text = ["KLAX", "san fr", "B738", "SWA", "", "7700"].randomElement(using: &random) ?? ""
        case 16: phone.startTask { await app.search.searchWorldwide() }
        case 17: if let result = app.search.results.randomElement(using: &random) { app.open(result) }
        case 18:
            let flights = app.core.tracks.value.tracks.values.map(\.callsign.string).sorted()
            let flight = flights.randomElement(using: &random) ?? "SWA535"
            phone.startTask { _ = try? await app.core.follower.follow(flight) }
        case 19: phone.startTask { try? await app.core.follower.stop() }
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
            phone.savesEnergy.send(.random(using: &random))
        case 27:
            phone.leaveApp()
            try await phone.wait(.random(in: 0...2, using: &random))
            phone.openApp()
        case 28: try await actInBackground(on: phone, &random)
        case 29: try await playRecording(on: phone, &random)
        case 30...32: openLink(on: phone, &random)
        case 33: phone.onScopeCall(Bool.random(using: &random) ? randomCall(&random) : nil)
        case 34...37: try await meetFriends(on: phone, &random)
        case 38...41: try await lookBack(on: phone, &random)
        case 42: try collectWithOtherPhone(of: phone, &random)
        default: try await useSight(of: phone, &random)
        }
    }

    @MainActor
    private func openLink(on phone: SimulatedPhone, _ random: inout SeededGenerator) {
        let aircraft = phone.app.scene.value?.flights.randomElement(using: &random)?.track.address ?? .test
        let links: [DeepLink] = [
            .radar, .nearby, .alerts, .dayPicture, .sounds, .photos, .spaceStation, .sight(nil), .sight(aircraft),
            .aircraft(aircraft), .card("B738"),
        ]
        if let link = links.randomElement(using: &random) {
            phone.onOpen(link, ([nil] + NotificationAction.allCases).randomElement(using: &random) ?? nil)
        }
    }

    /// Lets the user look around, take photos and say what is on them.
    @MainActor
    private func useSight(of phone: SimulatedPhone, _ random: inout SeededGenerator) async throws {
        let app = phone.app
        switch Int.random(in: 0..<8, using: &random) {
        case 0: app.openSight()
        case 1: app.isSightShown = false
        case 2:
            let target = app.scene.value?.nearbyFlights(at: app.clock.now).randomElement(using: &random)
            let position = target?.skyPosition
            phone.heldAttitude = DeviceAttitude(azimuth: position?.azimuth ?? 0, elevation: position?.elevation ?? 45)
        case 3: app.sight.zoom(by: .random(in: 0.5...2, using: &random))
        case 4:
            phone.camera = [.on, .denied, .unavailable].randomElement(using: &random) ?? .on
            (phone.isCameraBroken, phone.isMemoryFull) = (.random(using: &random), .random(using: &random))
            phone.allowsPhotoLibrary = .random(using: &random)
            phone.isPhotoLibraryFull = .random(using: &random)
        case 5: app.settings.usesCamera = .random(using: &random)
        case 6:
            if let photo = app.photos.photos.randomElement(using: &random),
                let candidate = photo.candidates?.randomElement(using: &random)
            {
                try await app.identify(candidate, on: photo.id)
                if Bool.random(using: &random) { try await app.putOnCard(photo.id) }
            }
        default: phone.startTask { await app.takePhoto() }
        }
    }

    /// Lets the user look at what the day has brought, and correct it.
    @MainActor
    private func lookBack(on phone: SimulatedPhone, _ random: inout SeededGenerator) async throws {
        let app = phone.app
        switch Int.random(in: 0..<5, using: &random) {
        case 0:
            let texts = DayPicture.Texts(date: "", counts: [], facts: [])
            if app.isDayPictureAvailable { _ = try await app.dayPicture { _, _ in texts } }
        case 1: _ = await app.core.heardAircraft()
        case 2:
            let flights = app.ownScene?.flights.filter { app.isInView($0.track.address, at: app.clock.now) } ?? []
            if let flight = flights.randomElement(using: &random) { await app.addSighting(of: flight.track.address) }
        case 3:
            let seen = app.collection?.entries.filter { $0.state == .seen } ?? []
            if let entry = seen.randomElement(using: &random) { try await app.removeSightings(of: entry.id) }
        default:
            let photos = app.photos.photos.filter { $0.libraryFailure != nil }
            guard let photo = photos.randomElement(using: &random), let original = photo.original else { return }
            if let picture = try? await app.core.pictures.data(of: original) { phone.deletedPictures.insert(picture) }
            try await app.photos.delete(photo.id)
        }
    }

    /// The user or a friend shares the scope.
    @MainActor
    private func randomCall(_ random: inout SeededGenerator) -> ScopeCall {
        let center = randomLocation(&random).coordinate ?? .sanFrancisco
        let scope = SharedScope(area: CoverageArea(center: center, radius: 50), range: 10, author: UUID())
        return ScopeCall(scope, isHost: .random(using: &random)) { _ in
        } onLeave: {
        }
    }

    func randomLocation(_ random: inout SeededGenerator) -> UserLocation {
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
        settings.announcesNewTypes = .random(using: &random)
        settings.announcesDay = .random(using: &random)
        settings.showsSunCrossings = .random(using: &random)
        settings.core.receiverAddress = Bool.random(using: &random) ? "raspberrypi.local" : ""
        settings.core.fixedLocation = Bool.random(using: &random) ? app.map.viewport.center : nil
        app.settings = settings
        app.radarSound = RadarSound.allCases.randomElement(using: &random) ?? .nothing
    }

    /// Lets a widget, Siri or the refresh in the background use the engine, also while the app is open.
    @MainActor
    private func actInBackground(on phone: SimulatedPhone, _ random: inout SeededGenerator) async throws {
        let app = phone.app
        switch Int.random(in: 0..<8, using: &random) {
        case 0: await app.refreshInBackground()
        case 1: _ = await app.findClosestAircraft()
        case 2: _ = await app.findHeardAircraft()
        case 3:
            if let aircraft = await app.findVisibleAircraft(labels: ["sky"]).randomElement(using: &random) {
                _ = try? await app.recordSighting(of: aircraft.id)
                #expect(await app.summary(of: aircraft.id)?.isSeen != false || aircraft.type == nil)
            }
        case 4: await app.follow(app.scene.value?.flights.randomElement(using: &random)?.track.address ?? .test)
        case 5: await app.stopFollowing()
        case 6:
            let details = LockedPicture.Details(
                azimuth: .random(in: 0...360, using: &random),
                elevation: .random(in: 0...90, using: &random),
                fieldOfView: .random(in: 2...40, using: &random)
            )
            try phone.takeLockedPicture(
                "locked \(phone.lockedPictures.count)",
                secondsAgo: .random(in: 0...400, using: &random),
                details: details
            )
        default:
            let widget = phone.device.makeCore(settings: phone.app.settings.core, location: .unknown)
            let location = phone.location
            _ = await WidgetTimeline.load(with: widget, isLocationDenied: location == .denied) { location }
        }
    }

    @MainActor
    private func playRecording(on phone: SimulatedPhone, _ random: inout SeededGenerator) async throws {
        // The controls are on the map.
        guard phone.app.tab == .radar, phone.app.isMapShown else { return }
        let map = phone.app.map
        if map.playback != nil, Bool.random(using: &random) { return map.stopPlayback() }
        guard let period = try await phone.app.core.recorder.periods().randomElement(using: &random) else { return }
        try await map.play(period.start...period.end)
        map.playback?.speed = PlaybackClock.Speed.allCases.randomElement(using: &random) ?? .normal
        map.playback?.position = .random(in: 0...1, using: &random)
        map.playback?.isPlaying = .random(using: &random)
    }
}
