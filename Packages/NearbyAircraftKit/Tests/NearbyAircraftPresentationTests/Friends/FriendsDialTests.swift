import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

@Suite("Friends around the user")
struct FriendsDialTests {
    private static let center = CGPoint(x: FriendsDial.size.width / 2, y: FriendsDial.size.height / 2)

    private func friend(_ name: String, at place: LocalPoint?) -> FriendProfile {
        FriendProfile(
            id: name,
            device: UUID(),
            name: name,
            points: 0,
            typeCount: 0,
            streak: 0,
            weekPoints: 0,
            week: 0,
            finds: [],
            place: place.map(LocalProjection(center: .sanFrancisco).coordinate),
            handoffs: [],
            takenHandoffs: []
        )
    }

    private func dial(_ friends: [FriendProfile]) -> FriendsDial {
        FriendsDial(of: friends, around: .sanFrancisco, units: .aviation)
    }

    @Test("are in their direction, the closest ones next to the middle")
    func placesFriends() throws {
        let dial = dial([
            friend("Far in the north", at: LocalPoint(x: 0, y: 900)), friend("East", at: LocalPoint(x: 100, y: 0)),
            friend("Secret", at: nil),
        ])
        #expect(dial.places.map(\.id) == ["East", "Far in the north"])
        let (east, north) = (try #require(dial.places.first), try #require(dial.places.last))
        #expect(east.position.x > Self.center.x)
        #expect(abs(east.position.y - Self.center.y) < 2)
        #expect(abs(north.position.x - Self.center.x) < 2)
        #expect(Self.center.y - north.position.y > east.position.x - Self.center.x)
        #expect(abs(east.distance - 100) < 1)
    }

    @Test("do not cover each other if they live in the same town", arguments: [2, 5, 10, 30])
    func separatesFriends(count: Int) {
        let dial = dial((0..<count).map { friend("Friend \($0)", at: LocalPoint(x: 3, y: 1)) })
        #expect(dial.places.count == min(count, 10))
        for (index, place) in dial.places.enumerated() {
            #expect(CGRect(origin: .zero, size: FriendsDial.size).insetBy(dx: 20, dy: 20).contains(place.position))
            for other in dial.places.dropFirst(index + 1) {
                let distance = hypot(place.position.x - other.position.x, place.position.y - other.position.y)
                #expect(distance > FriendsDial.placeDiameter)
            }
        }
    }

    @Test("get what is thrown in their direction, if it flies to them")
    func findsTarget() {
        let dial = dial([friend("East", at: LocalPoint(x: 100, y: 0)), friend("North", at: LocalPoint(x: 0, y: 100))])
        let everybody = ["East", "North"]
        #expect(dial.target(at: CGSize(width: 200, height: 40), among: everybody)?.id == "East")
        #expect(dial.target(at: CGSize(width: 20, height: -90), among: everybody)?.id == "North")
        #expect(dial.target(at: CGSize(width: 20, height: -90), among: ["East"]) == nil)
        // Nobody is in the west, and the last one was no throw.
        #expect(dial.target(at: CGSize(width: -200, height: 0), among: everybody) == nil)
        #expect(dial.target(at: CGSize(width: 20, height: 0), among: everybody) == nil)
    }

    @Test("light up when the beam meets them")
    func lightsUp() throws {
        let dial = dial([friend("East", at: LocalPoint(x: 100, y: 0))])
        let glow = try [91, 180, 250].map { try #require(dial.echoes(behind: $0).shapes.first).opacity }
        #expect(glow[0] > 0.9)
        #expect(glow == glow.sorted(by: >))
    }

    @Test("leave free places for others in an invitation")
    func invites() {
        func freePlaces(_ dial: FriendsDial) -> Int {
            (dial.drawing.shapes + dial.invitationDrawing().shapes).count { $0.style == .dashedLine }
        }
        #expect(freePlaces(dial([])) == 3)
        #expect(freePlaces(dial([friend("South", at: LocalPoint(x: 0, y: -100))])) == 3)
        // In the northeast, a hundred miles away, somebody already lives where a place would be.
        #expect(freePlaces(dial([friend("Northeast", at: LocalPoint(x: 62, y: 79))])) < 3)
    }

    @Test("make an aircraft turn to them by the shortest way")
    func turnsAircraft() {
        #expect(abs(FriendsDial.angle(toward: CGSize(width: 1, height: -100), from: 350) - 360.6) < 0.1)
        #expect(abs(FriendsDial.angle(toward: CGSize(width: -100, height: 0), from: 0) + 90) < 0.1)
    }
}
