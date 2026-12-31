import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

extension AppChaosTests {
    /// Lets the user do everything that they can do with their friend Alex, while iCloud fails now and then.
    @MainActor
    func meetFriends(on phone: SimulatedPhone, _ random: inout SeededGenerator) async throws {
        let (friends, cloud) = (phone.app.friends, phone.iCloud.cloud)
        guard friends.hasJoined else {
            phone.startTask { await friends.join(as: "Robin") }
            return
        }
        switch Int.random(in: 0..<10, using: &random) {
        case 0: phone.startTask { try? await friends.leave() }
        case 1: phone.startTask { _ = try? await friends.invitation() }
        case 2: phone.startTask { _ = try? await friends.renewInvitation() }
        case 3, 4: friends.sharesPlace.toggle()
        case 5: friends.name = ["Robin", "Rob", ""].randomElement(using: &random) ?? ""
        case 6:
            cloud.error = [nil, .noAccount, .isFull, .unavailable("test")].randomElement(using: &random) ?? nil
            cloud.losesResponses = .random(using: &random)
        case 7:
            let alex = SimulatedCloud.Account(user: "alex", cloud: cloud, clock: phone.iCloud.clock)
            if let link = try? await alex.invitation() { await phone.openInvitation(link) }
        case 8:
            let entry = try JSONEncoder().encode(randomFriend(of: phone, &random))
            for group in ["robin", "alex"] { cloud.add(entry, of: "alex", to: group) }
            await phone.onFriendsChange(.entries)
        default:
            guard let flight = phone.app.scene.value?.flights.randomElement(using: &random) else { return }
            phone.startTask {
                for recipient in await friends.recipients(of: flight.track.address) {
                    try? await friends.handOff(to: recipient)
                }
            }
        }
    }

    /// Lets the user see an aircraft while they have another iPhone with them.
    @MainActor
    func collectWithOtherPhone(of phone: SimulatedPhone, _ random: inout SeededGenerator) throws {
        let contact = AircraftCard.Contact(
            date: phone.date - .random(in: 0...1_000_000, using: &random),
            address: .test,
            name: "N1",
            registration: "N1",
            distance: 5,
            altitude: .feet(3000)
        )
        let types: [ShortCode] = ["B738", "A388", "C172", "E3TF"]
        let type = types.randomElement(using: &random) ?? "B738"
        let copy = CollectionCopy(
            firstContacts: [type: contact],
            firstSightings: [type: contact],
            airlines: [:],
            countries: ["US": contact.date],
            sightingDays: [LocalDay(contact.date, in: .losAngeles)],
            targets: [LocalDay(contact.date, in: .losAngeles): [.easy]],
            handoffCounts: [:]
        )
        let data = try JSONEncoder().encode(StoredCollectionCopy(collection: copy))
        phone.iCloud.cloud.setCollectionCopy(data, named: "other", of: phone.iCloud.user)
    }

    /// Returns what Alex shares. An aircraft is on its way to the user.
    @MainActor
    private func randomFriend(of phone: SimulatedPhone, _ random: inout SeededGenerator) throws -> FriendProfile {
        let track = phone.app.scene.value?.flights.randomElement(using: &random)?.track
        let handoff = Handoff(
            id: UUID(),
            recipient: "robin",
            aircraft: track?.address ?? .test,
            name: track?.name ?? "",
            type: track?.type ?? "B738",
            viewDate: phone.date + .random(in: -1000...1000, using: &random),
            azimuth: 270
        )
        return FriendProfile(
            id: "alex",
            device: UUID(),
            name: "Alex",
            points: .random(in: 0...500, using: &random),
            typeCount: 12,
            streak: 3,
            weekPoints: .random(in: 0...100, using: &random),
            week: LocalDay(phone.date, in: .losAngeles).week,
            finds: [FriendProfile.Find(type: "B52", day: LocalDay(phone.date, in: .losAngeles))],
            place: randomLocation(&random).coordinate,
            handoffs: [handoff],
            takenHandoffs: []
        )
    }

    /// Checks that nobody sees more of the user than the app says.
    @MainActor
    func expectPrivacy(of phone: SimulatedPhone) throws {
        let friends = phone.app.friends
        let profiles = try phone.iCloud.cloud.profiles(of: phone.iCloud.user)
        if !friends.hasJoined { #expect(profiles.isEmpty) }
        if !friends.sharesPlace, !friends.isPlaceStillShared { #expect(profiles.allSatisfy { $0.place == nil }) }
    }
}
