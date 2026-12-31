import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

@Suite("Gains of a sighting", .onSimulatedPhone)
struct SightingGainTests {
    @Test("begin with what is most special, and count the friends who had told the user about it")
    func areInOrder() throws {
        let phone = try SimulatedPhone()
        try phone.run {
            phone.openApp()
            try await phone.wait(5)
            let date = phone.app.clock.date
            let sighting = Sighting(type: "B738", isNewType: true, targets: [], points: 3, lastMeeting: date)
            #expect(phone.app.gains(of: sighting, senders: ["Sam"]) == [.newType, .meeting(date), .tip(from: "Sam")])
            #expect(phone.app.points(for: sighting, senders: ["Sam"]) == 3 + Handoff.points)

            let repetition = Sighting(type: "B738", isNewType: false, targets: [], points: 0, lastMeeting: nil)
            #expect(phone.app.gains(of: repetition, senders: []).isEmpty)
            #expect(phone.app.points(for: repetition, senders: []) == 0)
            try await phone.expectOrderlyExit()
        }
    }
}
