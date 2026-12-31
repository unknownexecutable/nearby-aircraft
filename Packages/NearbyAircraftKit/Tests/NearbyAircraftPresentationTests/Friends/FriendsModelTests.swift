import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

@Suite("Friends", .onSimulatedPhone)
struct FriendsModelTests {
    private let cloud = SimulatedCloud()
    private let robin: SimulatedPhone
    private let alex: SimulatedPhone

    /// Alex lives 100 miles east of Robin.
    private static let alexsPlace = LocalProjection(center: .sanFrancisco).coordinate(of: LocalPoint(x: 100, y: 0))
    /// Flies from Robin to Alex.
    private static let bomber = SimulatedAircraft(
        address: .test,
        callsign: "DOOM11",
        registration: "60-0001",
        type: "B52",
        start: Coordinate(clampingLatitude: 37.7, longitude: -122.5),
        heading: 85,
        groundSpeed: 420,
        altitude: 33_000,
        isMilitary: true
    )

    init() throws {
        robin = try SimulatedPhone(sky: SimulatedSky(aircraft: [Self.bomber]), user: "robin", cloud: cloud)
        alex = try SimulatedPhone(
            location: .known(Self.alexsPlace),
            sky: SimulatedSky(aircraft: []),
            user: "alex",
            cloud: cloud
        )
    }

    /// Robin sees the bomber and invites Alex.
    private func connect() throws {
        let link = Locked<URL?>(nil)
        try robin.run { [robin] in
            robin.openApp()
            try await robin.wait(10)
            await robin.app.addSighting(of: Self.bomber.address)
            await robin.app.friends.join(as: "Robin")
            let invitation = try await robin.app.friends.invitation()
            link.withLock { $0 = invitation }
            try await robin.wait(20)
        }
        let invitation = try #require(link.value)
        try alex.run { [alex] in
            alex.openApp()
            await alex.app.friends.join(as: "Alex")
            await alex.openInvitation(invitation)
            try await alex.wait(20)
        }
    }

    @Test("see each other after one has followed the link of the other")
    func connects() throws {
        try connect()
        try alex.run { [alex] in
            let friends = alex.app.friends
            #expect(alex.app.tab == .friends)
            #expect(friends.friends.map(\.name) == ["Robin"])
            #expect(friends.failure == nil)
            // To have seen the bomber is worth 60 points.
            #expect(friends.standings.map(\.profile.name) == ["Robin", "Alex"])
            #expect(friends.standings.map(\.rank) == [1, 2])
            #expect(friends.standings.map(\.isUser) == [false, true])
            #expect(friends.standings[0].points >= 60)
            #expect(friends.standings[1].points == 0)
            #expect(friends.standings.map(\.share) == [1, 0])
            #expect(friends.standings[0].bestFind?.code == "B52")
            // The simulated day is a Saturday.
            #expect(friends.race == .init(rival: "Robin", lead: -friends.standings[0].points, remainingDays: 2))
            #expect(friends.news.map(\.friend.name) == ["Robin"])
            #expect(friends.news.first?.types.map(\.code) == ["B52"])
            // The simulated day begins at noon. The friends only get to know the day.
            #expect(friends.news.first?.date == Date(timeIntervalSince1970: 1_798_315_200))
        }
        try robin.run { [robin] in
            await robin.onFriendsChange(.entries)
            #expect(robin.app.friends.friends.map(\.name) == ["Alex"])
        }
        #expect(robin.device.errors.value + alex.device.errors.value == [])
    }

    @Test("know nothing of the user before they join, and the place only if the user wants that")
    func protectsPrivacy() throws {
        try robin.run { [robin, cloud] in
            robin.openApp()
            try await robin.wait(400)
            robin.leaveApp()
            await robin.app.refreshInBackground()
            #expect(cloud.groups(visibleTo: "robin").isEmpty)
            #expect(!robin.app.friends.hasJoined && !robin.app.friends.sharesPlace)

            robin.openApp()
            await robin.app.friends.join(as: "Robin")
            _ = try await robin.app.friends.invitation()
            await robin.app.friends.synchronize()
            #expect(try cloud.profiles(in: "robin").map(\.place) == [nil])
            robin.app.friends.sharesPlace = true
            try await robin.wait(2)
            let place = Coordinate(clampingLatitude: 37.8, longitude: -122.4)
            #expect(place != .sanFrancisco)
            #expect(try cloud.profiles(in: "robin").map(\.place) == [place])

            // It disappears at once, or the user gets to know that it does not.
            cloud.error = .unavailable("test")
            robin.app.friends.sharesPlace = false
            try await robin.wait(2)
            #expect(robin.app.friends.isPlaceStillShared)
            cloud.error = nil
            robin.app.friends.sharesPlace = true
            robin.app.friends.sharesPlace = false
            try await robin.wait(2)
            #expect(try cloud.profiles(in: "robin").map(\.place) == [nil])
            #expect(!robin.app.friends.isPlaceStillShared)
        }
    }

    @Test(
        "do not see the place any more, even if the user leaves the app right after they have turned that off",
        arguments: [0, 0.2, 0.5, 0.9] as [Seconds]
    )
    func finishesSynchronization(delay: Seconds) throws {
        try connect()
        try robin.run { [robin, cloud] in
            robin.app.friends.sharesPlace = true
            try await robin.wait(5)
            #expect(try cloud.profiles(of: "robin").contains { $0.place != nil })
            robin.leaveApp()
            try await robin.wait(5)
            // The app reaches the friends as soon as it is open.
            robin.openApp()
            try await robin.wait(delay)
            robin.app.friends.sharesPlace = false
            robin.leaveApp()
            // While the app has a background task, iOS does not suspend it.
            while robin.backgroundTaskCount > 0 { try await robin.wait(0.1) }
            #expect(try cloud.profiles(of: "robin").allSatisfy { $0.place == nil })
            #expect(!robin.app.friends.isPlaceStillShared)
        }
    }

    @Test("know after the next launch what the user has changed, or the user reads that it will be lost")
    func reportsUnstoredChange() throws {
        try robin.run { [robin] in
            robin.openApp()
            let app = robin.app
            await app.friends.join(as: "Robin")
            #expect(app.problem == nil)
            robin.isStorageFull = true
            app.friends.sharesPlace = true
            #expect(app.problem == .changeNotStored)
            // Later, there is space again.
            robin.leaveApp()
            try await robin.wait(5)
            robin.isStorageFull = false
            robin.openApp()
        }
        try robin.killApp()
        try robin.run { [robin] in
            #expect(robin.app.friends.sharesPlace)
            robin.openApp()
            robin.isStorageFull = true
            try await robin.app.friends.leave()
            #expect(robin.app.problem == .changeNotStored)
        }
    }

    @Test("say that the place may still be shared if iCloud has stored it without the phone getting to know that")
    func doubtsLostResponses() throws {
        try robin.run { [robin, cloud] in
            robin.openApp()
            let friends = robin.app.friends
            await friends.join(as: "Robin")
            _ = try await friends.invitation()
            await friends.synchronize()
            cloud.losesResponses = true
            friends.sharesPlace = true
            try await robin.wait(2)
            #expect(friends.failure != nil)
            #expect(try cloud.profiles(of: "robin").allSatisfy { $0.place != nil })
            cloud.error = .unavailable("test")
            friends.sharesPlace = false
            try await robin.wait(2)
            #expect(friends.isPlaceStillShared)

            (cloud.error, cloud.losesResponses) = (nil, false)
            await friends.synchronize()
            #expect(!friends.isPlaceStillShared)
            #expect(try cloud.profiles(of: "robin").map(\.place) == [nil])
        }
    }

    @Test("store something only if it has changed")
    func sharesChangesOnly() throws {
        try connect()
        try robin.run { [robin, cloud] in
            await robin.app.friends.synchronize()
            let count = cloud.shareCount
            for _ in 0..<3 { await robin.app.friends.synchronize() }
            #expect(cloud.shareCount == count)
            robin.app.friends.name = " Robin B. "
            await robin.app.friends.synchronize()
            robin.app.friends.name = " "
            await robin.app.friends.synchronize()
            #expect(cloud.shareCount == count + 1)
            #expect(robin.app.friends.standings.first?.profile.name == "Robin B.", "A name cannot be empty.")
        }
    }

    @Test("see a new name when the user has finished typing it, or the user reads that it will be lost")
    func sharesName() throws {
        try connect()
        try robin.run { [robin, cloud] in
            let friends = robin.app.friends
            friends.name = "Robin B."
            friends.shareName()
            try await robin.wait(10)
            #expect(try cloud.profiles(of: "robin").map(\.name) == ["Robin B."])
            robin.isStorageFull = true
            friends.name = "Robin"
            #expect(robin.app.problem == nil)
            friends.shareName()
            #expect(robin.app.problem == .changeNotStored)
        }
    }

    @Test("see one person with the largest collection, also if that person has several devices")
    func joinsDevices() throws {
        try connect()
        // Another phone of Robin, with a collection of its own.
        let other = try SimulatedPhone(sky: SimulatedSky(aircraft: []), user: "robin", cloud: cloud)
        let handoff = Handoff(
            id: UUID(),
            recipient: "alex",
            aircraft: .test,
            name: "DOOM11",
            type: "B52",
            viewDate: other.device.simulation.clock.date + 600,
            azimuth: 270
        )
        try other.run {
            other.openApp()
            await other.app.friends.join(as: "Robin")
            try await other.app.core.handoffs.add(handoff)
        }
        // iCloud wakes up the first one.
        try robin.run { [robin] in await robin.onFriendsChange(.entries) }
        try other.run {
            await other.app.friends.synchronize()
            let standing = try #require(other.app.friends.standings.first { $0.isUser })
            #expect(standing.points >= 60)
        }
        #expect(try cloud.profiles(in: "robin").filter { $0.id == "robin" }.count == 2)
        try alex.run { [alex] in
            await alex.onFriendsChange(.entries)
            let robin = try #require(alex.app.friends.friends.first)
            #expect(alex.app.friends.friends.count == 1)
            #expect(robin.typeCount == 1)
            #expect(alex.app.friends.standings[0].points >= 60)
            #expect(alex.app.friends.incomingHandoffs.map(\.id) == [handoff.id])
        }
        try other.run { try await other.app.friends.leave() }
        #expect(try cloud.profiles(in: "robin").isEmpty)
    }

    @Test("do not see any more what the user has shared before they have installed the app again")
    func forgetsEarlierInstallation() throws {
        try connect()
        try robin.run { [robin] in
            robin.app.friends.sharesPlace = true
            try await robin.wait(2)
        }
        #expect(try cloud.profiles(of: "robin").contains { $0.place != nil })
        let new = try SimulatedPhone(sky: SimulatedSky(aircraft: []), user: "robin", cloud: cloud)
        try new.run {
            new.openApp()
            let friends = new.app.friends
            // An impatient user.
            async let first: Void = friends.join(as: "Robin")
            async let second: Void = friends.join(as: "Robin")
            _ = await (first, second)
            #expect(friends.friends.map(\.name) == ["Alex"], "The group is still there.")
        }
        #expect(try cloud.profiles(of: "robin").map(\.place) == [nil])
    }

    @Test("find several types on a day, of which the rarest one is the first news")
    func sortsNews() throws {
        try connect()
        let day = LocalDay(alex.device.simulation.clock.date, in: .losAngeles)
        try alex.run { [alex, cloud] in
            var robin = try #require(try cloud.profiles(of: "robin").first)
            robin.finds = [("B738", 0), ("A388", 0), ("U2", 0), ("DC3", 1)].map { type, daysAgo in
                FriendProfile.Find(type: type, day: day.advanced(by: -daysAgo))
            }
            cloud.replaceEntries(of: "robin", with: try JSONEncoder().encode(robin))
            await alex.app.friends.synchronize()
            #expect(alex.app.friends.news.map { $0.types.map(\.code) } == [["U2", "A388", "B738"], ["DC3"]])
        }
    }

    @Test("get to know the handoffs only in the groups of the recipient")
    func hidesHandoffs() throws {
        try connect()
        let kim = try SimulatedPhone(sky: SimulatedSky(aircraft: []), user: "kim", cloud: cloud)
        let link = Locked<URL?>(nil)
        try kim.run {
            kim.openApp()
            await kim.app.friends.join(as: "Kim")
            let invitation = try await kim.app.friends.invitation()
            link.withLock { $0 = invitation }
            await kim.app.friends.synchronize()
        }
        let invitation = try #require(link.value)
        try robin.run { [robin, cloud] in
            await robin.openInvitation(invitation)
            let handoff = Handoff(
                id: UUID(),
                recipient: "alex",
                aircraft: .test,
                name: "DOOM11",
                type: "B52",
                viewDate: robin.device.simulation.clock.date + 600,
                azimuth: 270
            )
            try await robin.app.core.handoffs.add(handoff)
            await robin.app.friends.synchronize()
            // Kim does not know Alex.
            #expect(try cloud.profiles(in: "robin").flatMap(\.handoffs) == [handoff])
            #expect(try cloud.profiles(in: "kim").map(\.id) == ["kim", "robin"])
            #expect(try cloud.profiles(in: "kim").flatMap(\.handoffs) == [])
        }
    }

    @Test("still get what is new if another group does not accept it")
    func sharesWithOtherGroups() throws {
        try connect()
        try alex.run { [alex, cloud] in
            _ = try await alex.app.friends.invitation()
            cloud.fillGroup(of: "robin")
            alex.app.friends.name = "Alexis"
            await alex.app.friends.synchronize()
            #expect(alex.app.friends.failure == .isGroupFull)
        }
        #expect(try cloud.profiles(in: "robin").map(\.name) == ["Alex", "Robin"])
        #expect(try cloud.profiles(in: "alex").map(\.name) == ["Alexis"])
    }

    @Test("cannot be joined with a link to a group that does not exist any more")
    func reportsFailedInvitation() throws {
        try alex.run { [alex] in
            alex.openApp()
            await alex.app.friends.join(as: "Alex")
            await alex.openInvitation(URL(filePath: "/share/nobody"))
            try await alex.wait(10)
            #expect(alex.app.tab == .friends)
            #expect(alex.app.friends.invitationFailure != nil)
        }
    }

    @Test("get points when an aircraft of one is seen by the other")
    func handOff() throws {
        try connect()
        try alex.run { [alex] in
            alex.app.friends.sharesPlace = true
            await alex.app.friends.synchronize()
        }
        try robin.run { [robin] in
            let friends = robin.app.friends
            await friends.synchronize()
            let recipient = try #require(await friends.recipients(of: Self.bomber.address).first)
            #expect(recipient.friend.name == "Alex")
            // It has to fly about 70 miles until it is high enough above the horizon.
            let delay = recipient.view.time - robin.app.clock.now
            #expect((300...900).contains(delay))
            #expect(abs(signedDegrees(recipient.view.position.azimuth - 270)) < 20)
            #expect(friends.handoffState(of: Self.bomber.address, to: recipient.friend) == nil)
            let offer = try #require(await friends.offers().first)
            #expect(offer.id == Self.bomber.address)
            #expect(offer.recipients.map(\.friend.name) == ["Alex"])
            #expect(friends.dial(units: .aviation).places.map(\.friend.name) == ["Alex"])
            try await friends.handOff(to: recipient)
            #expect(await friends.offers().isEmpty)
            #expect(friends.handoffState(of: Self.bomber.address, to: recipient.friend) == .shared)
        }
        try alex.run { [alex] in
            await alex.onFriendsChange(.entries)
            let handoff = try #require(alex.app.friends.incomingHandoffs.first)
            #expect(handoff.sender.name == "Robin")
            #expect(handoff.handoff.name == "DOOM11")
            #expect(handoff.handoff.type == "B52")

            // Now it is there.
            var bomber = Self.bomber
            bomber.start = Self.alexsPlace
            alex.device.network.sky = SimulatedSky(aircraft: [bomber])
            try await alex.wait(20)
            #expect(alex.app.awaitedAircraft.contains(Self.bomber.address))
            let points = try #require(alex.app.collection).points
            await alex.app.addSighting(of: Self.bomber.address)
            guard case .sighting(let sighting, let senders) = alex.app.page else {
                Issue.record("The sighting is not shown.")
                return
            }
            #expect(senders == ["Robin"])
            try await alex.wait(1)
            #expect(try #require(alex.app.collection).points == points + sighting.points + 5)
            #expect(alex.app.friends.incomingHandoffs.isEmpty)
        }
        try robin.run { [robin] in
            let points = try #require(robin.app.collection).points
            await robin.onFriendsChange(.entries)
            await robin.onFriendsChange(.entries)
            try await robin.wait(1)
            #expect(try #require(robin.app.collection).points == points + 5)
        }
        #expect(robin.device.errors.value + alex.device.errors.value == [])
    }

    @Test("get further aircraft after the first ones")
    func offersFurtherAircraft() throws {
        try connect()
        try alex.run { [alex] in
            alex.app.friends.sharesPlace = true
            await alex.app.friends.synchronize()
        }
        robin.device.network.sky = SimulatedSky(
            aircraft: (UInt32(0)..<7).map { index in
                var bomber = Self.bomber
                bomber.address = AircraftAddress(rawValue: 0xAE0001 + index)
                bomber.callsign = ShortCode("DOOM2\(index)")
                return bomber
            }
        )
        try robin.run { [robin] in
            let friends = robin.app.friends
            await friends.synchronize()
            try await robin.wait(30)
            let offers = await friends.offers()
            #expect(offers.count == 6)
            for offer in offers { try await friends.handOff(to: try #require(offer.recipients.first)) }
            let further = await friends.offers()
            #expect(!further.isEmpty)
            #expect(Set(further.map(\.id)).isDisjoint(with: offers.map(\.id)))
        }
    }

    @Test("get each aircraft only once, even if the app is still asking for the routes of others")
    func offersOnce() throws {
        try connect()
        try alex.run { [alex] in
            alex.app.friends.sharesPlace = true
            await alex.app.friends.synchronize()
        }
        var airliner = Self.bomber
        (airliner.address, airliner.callsign) = (AircraftAddress(rawValue: 0xA00002), "SKW5000")
        // It would take almost an hour, so the app asks for its route.
        (airliner.type, airliner.isMilitary, airliner.groundSpeed) = ("E75L", false, 110)
        robin.device.network.sky = SimulatedSky(aircraft: [Self.bomber, airliner])
        try robin.run { [robin] in
            let friends = robin.app.friends
            await friends.synchronize()
            try await robin.wait(30)
            let recipient = try #require(await friends.recipients(of: Self.bomber.address).first)
            robin.device.network[.routes] = .slow
            let areFree = Task {
                await friends.offers().allSatisfy { friends.handoffState(of: $0.id, to: recipient.friend) == nil }
            }
            while robin.device.network.requests(to: .routes).isEmpty { try await robin.wait(0.01) }
            try await friends.handOff(to: recipient)
            #expect(await areFree.value)
        }
    }

    @Test("do not make the app ask again and again for the route of an aircraft that flies to none of them")
    func asksForRoutesOnce() throws {
        try connect()
        try alex.run { [alex] in
            alex.app.friends.sharesPlace = true
            await alex.app.friends.synchronize()
        }
        // Heads for Alex, but it would take almost an hour. The server does not know its route.
        var airliner = Self.bomber
        airliner.callsign = "SKW5000"
        airliner.type = "E75L"
        airliner.isMilitary = false
        airliner.groundSpeed = 110
        robin.device.network.sky = SimulatedSky(aircraft: [airliner])
        try robin.run { [robin] in
            let friends = robin.app.friends
            await friends.synchronize()
            try await robin.wait(30)
            for _ in 0..<4 {
                #expect(await friends.offers().isEmpty)
                try await robin.wait(15)
            }
            #expect(robin.device.network.requests(to: .routes).count == 1)
            // It can turn, or the server can get to know the route.
            try await robin.wait(600)
            #expect(await friends.offers().isEmpty)
            #expect(robin.device.network.requests(to: .routes).count == 2)
        }
    }

    @Test("appear in the order in which an aircraft reaches them")
    func sortsRecipients() throws {
        try connect()
        try alex.run { [alex] in
            alex.app.friends.sharesPlace = true
            await alex.app.friends.synchronize()
        }
        var kim = try #require(try cloud.profiles(of: "alex").first)
        // The names and identifiers have the opposite order.
        kim = FriendProfile(
            id: "zoe",
            device: UUID(),
            name: "Zoe",
            points: 0,
            typeCount: 0,
            streak: 0,
            weekPoints: 0,
            week: kim.week,
            finds: [],
            place: LocalProjection(center: .sanFrancisco).coordinate(of: LocalPoint(x: 80, y: 0)),
            handoffs: [],
            takenHandoffs: []
        )
        cloud.add(try JSONEncoder().encode(kim), of: "zoe", to: "robin")
        try robin.run { [robin] in
            await robin.app.friends.synchronize()
            let recipients = await robin.app.friends.recipients(of: Self.bomber.address)
            #expect(recipients.map(\.friend.name) == ["Zoe", "Alex"])
        }
    }

    @Test("get an aircraft as soon as iCloud is available again, and until then, the user knows that they have to wait")
    func waitsForCloud() throws {
        try connect()
        try alex.run { [alex] in
            alex.app.friends.sharesPlace = true
            await alex.app.friends.synchronize()
        }
        try robin.run { [robin, cloud] in
            let friends = robin.app.friends
            await friends.synchronize()
            let recipient = try #require(await friends.recipients(of: Self.bomber.address).first)
            robin.network.send(NetworkState(isOnline: false, dataUsage: .unrestricted))
            cloud.error = .unavailable("test")
            // The storage is full, too.
            try robin.device.folder.setAvailable(false)
            robin.isStorageFull = true
            try await friends.handOff(to: recipient)
            #expect(friends.handoffState(of: Self.bomber.address, to: recipient.friend) == .waiting)
            cloud.error = nil
            robin.network.send(NetworkState(isOnline: true, dataUsage: .unrestricted))
            try await robin.wait(5)
            #expect(friends.handoffState(of: Self.bomber.address, to: recipient.friend) == .shared)
            try robin.device.folder.setAvailable(true)
        }
        try alex.run { [alex] in
            await alex.onFriendsChange(.entries)
            #expect(alex.app.friends.incomingHandoffs.count == 1)
        }
    }

    @Test("notify the user of a handoff once")
    func notifiesOnce() throws {
        try connect()
        let handoff = Handoff(
            id: UUID(),
            recipient: "alex",
            aircraft: .test,
            name: "DOOM11",
            type: "B52",
            viewDate: alex.device.simulation.clock.date + 600,
            azimuth: 270
        )
        try robin.run { [robin] in
            try await robin.app.core.handoffs.add(handoff)
            await robin.app.friends.synchronize()
        }
        try alex.run { [alex] in
            alex.leaveApp()
            try await alex.wait(5)
            for _ in 0..<3 { await alex.app.refreshInBackground() }
            #expect(alex.takeScheduledRefresh())
            #expect(alex.notifiedHandoffs.map(\.id) == [handoff.id])
            // After the aircraft has passed, nobody has to look up.
            try await alex.wait(1600)
            #expect(alex.app.friends.incomingHandoffs.isEmpty)
        }
    }

    @Test("notify the user of a handoff that arrives right after they have left the app")
    func notifiesAfterLeavingApp() throws {
        try connect()
        try robin.run { [robin] in
            let handoff = Handoff(
                id: UUID(),
                recipient: "alex",
                aircraft: .test,
                name: "DOOM11",
                type: "B52",
                viewDate: robin.device.simulation.clock.date + 600,
                azimuth: 270
            )
            try await robin.app.core.handoffs.add(handoff)
            await robin.app.friends.synchronize()
        }
        try alex.run { [alex] in
            alex.app.friends.startSynchronization()
            alex.leaveApp()
            while alex.backgroundTaskCount > 0 { try await alex.wait(0.1) }
            #expect(alex.notifiedHandoffs.count == 1)
        }
    }

    @Test("notify the user of each handoff once, also if the app looks for new ones twice at the same time")
    func notifiesOnceAtTheSameTime() throws {
        try connect()
        try robin.run { [robin] in
            for name in ["DOOM11", "DOOM12"] {
                let handoff = Handoff(
                    id: UUID(),
                    recipient: "alex",
                    aircraft: .test,
                    name: name,
                    type: "B52",
                    viewDate: robin.device.simulation.clock.date + 600,
                    azimuth: 270
                )
                try await robin.app.core.handoffs.add(handoff)
            }
            await robin.app.friends.synchronize()
        }
        try alex.run { [alex] in
            alex.leaveApp()
            try await alex.wait(5)
            await alex.app.friends.synchronize()
            let count = alex.notifiedHandoffs.count
            alex.setValue([Handoff.ID](), for: .announcedHandoffs)
            let environment = alex.app.core.environment
            let calls = (0..<2).map { _ in environment.startMainTask { await alex.app.notifyOfHandoffs() } }
            for call in calls { await call.value }
            #expect(alex.notifiedHandoffs.count == count + 2)
        }
    }

    @Test("do not notify the user of an aircraft that has already passed when iCloud reports it")
    func ignoresLateHandoffs() throws {
        try connect()
        try robin.run { [robin] in
            let handoff = Handoff(
                id: UUID(),
                recipient: "alex",
                aircraft: .test,
                name: "DOOM11",
                type: "B52",
                viewDate: robin.device.simulation.clock.date - 120,
                azimuth: 270
            )
            try await robin.app.core.handoffs.add(handoff)
            await robin.app.friends.synchronize()
        }
        try alex.run { [alex] in
            alex.leaveApp()
            try await alex.wait(5)
            await alex.onFriendsChange(.entries)
            #expect(alex.notifiedHandoffs.isEmpty)
        }
    }

    @Test("begin at zero every Monday")
    func beginsEveryWeek() throws {
        try connect()
        try alex.run { [alex] in
            #expect(alex.app.friends.standings[0].points > 0)
            // The simulated day is a Saturday.
            alex.device.simulation.clock.error = 2 * 86_400
            #expect(alex.app.friends.standings.map(\.points) == [0, 0])
            #expect(alex.app.friends.standings.map(\.rank) == [1, 1])
            #expect(alex.app.friends.standings.map(\.profile.name) == ["Alex", "Robin"])
        }
    }

    @Test("remain known while iCloud is not available")
    func survivesOutage() throws {
        try connect()
        try alex.killApp()
        try alex.run { [alex, cloud] in
            cloud.error = .noAccount
            alex.openApp()
            try await alex.wait(20)
            #expect(alex.app.friends.friends.map(\.name) == ["Robin"])
            #expect(alex.app.friends.standings.count == 2)
            #expect(alex.app.friends.failure == .noAccount)
            cloud.error = nil
            await alex.app.friends.synchronize()
            #expect(alex.app.friends.failure == nil)
        }
    }

    @Test("lose the group of the user when the user makes a new link")
    func renewsInvitation() throws {
        try connect()
        let links = Locked<[URL?]>([])
        try robin.run { [robin, cloud] in
            let friends = robin.app.friends
            let old = try await friends.invitation()
            await friends.synchronize()
            cloud.error = .noAccount
            await #expect(throws: FriendCloudError.noAccount) { try await friends.renewInvitation() }
            #expect(friends.friends.map(\.name) == ["Alex"])
            cloud.error = nil
            let new = try await friends.renewInvitation()
            #expect(new != old)
            let again = try await friends.invitation()
            #expect(again == new)
            await friends.synchronize()
            #expect(friends.failure == nil)
            #expect(friends.friends.isEmpty)
            let members = try cloud.profiles(in: "robin").map(\.name)
            #expect(members == ["Robin"])
            links.withLock { $0 = [old, new] }
        }
        let (old, new) = (try #require(links.value[0]), try #require(links.value[1]))
        try alex.run { [alex] in
            let friends = alex.app.friends
            await friends.synchronize()
            #expect(friends.friends.isEmpty)
            await alex.openInvitation(old)
            #expect(friends.invitationFailure != nil)
            #expect(friends.friends.isEmpty)
            await alex.openInvitation(new)
            #expect(friends.friends.map(\.name) == ["Robin"])
        }
    }

    @Test("forget the user after they have left")
    func leaves() throws {
        try connect()
        try alex.run { [alex, cloud] in
            cloud.error = .noAccount
            await #expect(throws: FriendCloudError.noAccount) { try await alex.app.friends.leave() }
            #expect(alex.app.friends.hasJoined)
            cloud.error = nil
            alex.startTask { await #expect(throws: Never.self) { try await alex.app.friends.leave() } }
            // Many users will close the app at once, to delete it.
            alex.leaveApp()
            while alex.backgroundTaskCount > 0 { try await alex.wait(0.1) }
            #expect(!alex.app.friends.hasJoined)
            #expect(alex.app.friends.friends.isEmpty)
            #expect(cloud.groups(visibleTo: "alex").isEmpty)
            try await alex.wait(400)
            #expect(try cloud.profiles(in: "robin").map(\.id) == ["robin"])
        }
    }

    @Test(
        "forget the user even if iOS terminates the app while they are leaving",
        arguments: [0.1, 0.5, 0.7] as [Seconds]
    )
    func leavesAfterRestart(delay: Seconds) throws {
        try connect()
        try alex.run { [alex] in
            alex.startTask { try? await alex.app.friends.leave() }
            try await alex.wait(delay)
        }
        try alex.killApp()
        try alex.run { [alex] in
            #expect(alex.app.friends.isLeaving)
            alex.openApp()
            try await alex.wait(5)
            #expect(!alex.app.friends.hasJoined)
        }
        #expect(try cloud.profiles(of: "alex").isEmpty)
        #expect(cloud.groups(visibleTo: "alex").isEmpty)
    }

    @Test(
        "do not keep anything that was on its way when the user has left",
        arguments: [0, 0.3, 0.6, 0.9, 1.2] as [Seconds]
    )
    func waitsBeforeLeaving(delay: Seconds) throws {
        try connect()
        try alex.run { [alex] in
            alex.app.friends.sharesPlace = true
            try await alex.wait(delay)
            async let leaving: Void = try alex.app.friends.leave()
            alex.app.friends.name = "Alexis"
            await alex.app.friends.synchronize()
            try await leaving
            try await alex.wait(5)
            #expect(!alex.app.friends.hasJoined)
            #expect(alex.app.friends.failure == nil)
        }
        #expect(try cloud.profiles(of: "alex").isEmpty)
    }

    @Test("cannot get an aircraft at the place of somebody whose app has been silent for weeks")
    func ignoresOldPlace() throws {
        try connect()
        try alex.run { [alex] in
            alex.app.friends.sharesPlace = true
            try await alex.wait(2)
        }
        for (days, count) in [(0, 1), (28, 1), (42, 0)] {
            robin.device.simulation.clock.error = Double(days) * 86_400
            try robin.run { [robin] in
                await robin.app.friends.synchronize()
                let recipients = await robin.app.friends.recipients(of: Self.bomber.address)
                #expect(recipients.count == count, "\(days) days")
            }
        }
    }

    @Test("are not confused by an entry of another version of the app")
    func ignoresUnknownEntries() throws {
        try connect()
        cloud.replaceEntries(of: "robin", with: Data("[1]".utf8))
        try alex.run { [alex] in
            await alex.app.friends.synchronize()
            #expect(alex.app.friends.friends.isEmpty)
            #expect(alex.app.friends.failure == nil)
        }
        try robin.run { [robin] in await robin.app.friends.synchronize() }
        try alex.run { [alex] in
            await alex.app.friends.synchronize()
            #expect(alex.app.friends.friends.map(\.name) == ["Robin"])
        }
    }
}
