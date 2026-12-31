import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

@Suite("Sounds of the radar", .onSimulatedPhone)
struct SoundTests {
    private let phone: SimulatedPhone

    init() throws {
        // It circles in the east, so slowly that it stays there.
        let aircraft = SimulatedAircraft(
            address: AircraftAddress(rawValue: 1),
            callsign: "UAL12",
            type: "B738",
            start: LocalProjection(center: .sanFrancisco).coordinate(of: LocalPoint(x: 6, y: 0)),
            heading: 90,
            groundSpeed: 80,
            altitude: 12_000,
            turnRate: 5
        )
        phone = try SimulatedPhone(sky: SimulatedSky(aircraft: [aircraft]))
    }

    @Test("has a note for an aircraft whenever the beam meets it, if the user wants to hear it")
    func playsNotes() throws {
        try phone.run { [phone] in
            phone.openApp()
            try await phone.wait(30)
            #expect(phone.playedSounds.isEmpty)
            phone.app.radarSound = .notes
            // It does not notice at once that the user wants to hear it.
            try await phone.wait(1)
            let earlierCount = phone.playedSounds.count
            try await phone.wait(3 * ScopeDisplay.turnDuration)
            let sounds = phone.playedSounds.dropFirst(earlierCount)
            #expect(sounds.map(\.sound) == Array(repeating: .note(for: .feet(12_000)), count: 3))
            for (_, volume, time) in sounds {
                let direction = ScopeDisplay.beamDirection(at: phone.app.clock.date(of: time))
                #expect(abs(signedDegrees(direction - 90)) < 12)
                #expect(volume > 0.2 && volume < 1)
            }

            // The beam cannot be seen there.
            phone.app.tab = .today
            try await phone.wait(1)
            let count = phone.playedSounds.count
            try await phone.wait(20)
            #expect(phone.playedSounds.count == count)
        }
    }

    @Test("has a note when the user moves the beam across an aircraft, in both directions")
    func followsHand() throws {
        try phone.run { [phone] in
            phone.openApp()
            try await phone.wait(30)
            let center = try #require(phone.app.scope.center)
            func point(_ direction: Degrees) -> CGPoint {
                let angle = direction * radiansPerDegree
                return CGPoint(x: center.x + 100 * sin(angle), y: center.y - 100 * cos(angle))
            }
            phone.app.radarSound = .notes
            let (address, clock) = (AircraftAddress(rawValue: 1), phone.app.clock)
            let bearing = try #require(phone.app.ownScene?.nearbyFlight(address, at: clock.now)).skyPosition.azimuth
            // The beam starts where it is. The finger has to turn it to 30 degrees before the aircraft.
            phone.app.turnBeam(from: point(0), to: point(0))
            try await phone.wait(1)
            let distance = compassDegrees(bearing - 30 - phone.app.scope.beam(at: clock.now).direction)
            for part in stride(from: 0.1, through: 1, by: 0.1) {
                phone.app.turnBeam(from: point(0), to: point(distance * part))
                try await phone.wait(0.1)
            }
            let count = phone.playedSounds.count
            phone.app.turnBeam(from: point(0), to: point(distance + 60))
            try await phone.wait(0.1)
            #expect(phone.playedSounds.count == count + 1)
            try await phone.wait(5)
            #expect(phone.playedSounds.count == count + 1)
            phone.app.turnBeam(from: point(0), to: point(distance))
            try await phone.wait(0.1)
            #expect(phone.playedSounds.count == count + 2)
        }
    }

    @Test("does not interrupt the voice, and is silent if the user does not want sounds")
    func respectsSettings() throws {
        try phone.run { [phone] in
            phone.openApp()
            try await phone.wait(1)
            phone.app.play(.stamp)
            #expect(phone.playedSounds.map(\.sound) == [.stamp])
            phone.app.radarSound = .voice
            phone.app.play(.stamp)
            phone.app.radarSound = .nothing
            phone.app.settings.playsSounds = false
            phone.app.play(.stamp)
            #expect(phone.playedSounds.count == 1)
        }
    }
}
