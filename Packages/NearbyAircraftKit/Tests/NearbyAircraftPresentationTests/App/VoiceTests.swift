import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

@Suite("Voice", .onSimulatedPhone)
struct VoiceTests {
    /// An aircraft in the north that circles slowly.
    private static func aircraft(_ callsign: ShortCode, _ address: UInt32, miles: Double) -> SimulatedAircraft {
        SimulatedAircraft(
            address: AircraftAddress(rawValue: address),
            callsign: callsign,
            type: "B738",
            start: LocalProjection(center: .sanFrancisco).coordinate(of: LocalPoint(x: 0, y: miles)),
            heading: 90,
            groundSpeed: 80,
            altitude: 12_000,
            turnRate: 5
        )
    }

    @Test("mentions every aircraft that comes closest once")
    func speaksOnce() throws {
        let phone = try SimulatedPhone(sky: SimulatedSky(aircraft: [Self.aircraft("UAL12", 1, miles: 6)]))
        try phone.run {
            phone.heldAttitude = DeviceAttitude(azimuth: 90, elevation: 0)
            phone.openApp()
            try await phone.wait(30)
            #expect(phone.spokenCalls.isEmpty)
            #expect(phone.motionUses.isEmpty)
            phone.app.radarSound = .voice
            try await phone.wait(120)
            #expect(phone.motionUses == [.voice])
            let call = try #require(phone.spokenCalls.first)
            #expect(phone.spokenCalls.count == 1)
            #expect(call.airline == "United Airlines")
            // The user looks to the east.
            #expect(call.place == .clock(9))

            phone.device.network.sky = SimulatedSky(
                aircraft: [Self.aircraft("UAL12", 1, miles: 6), Self.aircraft("DAL5", 2, miles: 3)]
            )
            try await phone.wait(60)
            #expect(phone.spokenCalls.map(\.airline) == ["United Airlines", "Delta Air Lines"])
            phone.app.radarSound = .nothing
            try await phone.wait(2)
            #expect(phone.motionUses.isEmpty)
        }
    }

    @Test("is silent about aircraft that are not received any more")
    func ignoresOldReports() throws {
        let phone = try SimulatedPhone(sky: SimulatedSky(aircraft: [Self.aircraft("UAL12", 1, miles: 6)]))
        try phone.run {
            phone.openApp()
            try await phone.wait(30)
            for server in SimulatedNetwork.Server.allCases { phone.device.network[server] = .unreachable }
            try await phone.wait(100)
            #expect(phone.app.closestAircraft != nil, "The scope still shows where it should be.")
            phone.app.radarSound = .voice
            try await phone.wait(30)
            #expect(phone.spokenCalls.isEmpty)
            for server in SimulatedNetwork.Server.allCases { phone.device.network[server] = .normal }
            try await phone.wait(120)
            #expect(phone.spokenCalls.count == 1)
        }
    }

    @Test("says where to look even if the compass only knows magnetic north")
    func considersMagneticNorth() throws {
        let sky = [Self.aircraft("UAL12", 1, miles: 6)] + .airliners(magneticVariation: 13)
        let phone = try SimulatedPhone(sky: SimulatedSky(aircraft: sky))
        try phone.run {
            // The user looks at 113 degrees, so the north is at 8.2 o'clock and not at 8.7.
            phone.heldAttitude = DeviceAttitude(azimuth: 100, elevation: 0, isMagnetic: true)
            phone.openApp()
            phone.app.radarSound = .voice
            try await phone.wait(30)
            #expect(phone.spokenCalls.map(\.place) == [.clock(8)])
        }
    }

    @Test("is silent when the user leaves the app, and does not begin by itself later")
    func endsWithApp() throws {
        let phone = try SimulatedPhone(sky: SimulatedSky(aircraft: [Self.aircraft("UAL12", 1, miles: 6)]))
        try phone.run {
            phone.openApp()
            phone.app.radarSound = .voice
            try await phone.wait(2)
            #expect(phone.motionUses == [.voice])
            phone.leaveApp()
            try await phone.wait(60)
            #expect(phone.motionUses.isEmpty)
            #expect(phone.spokenCalls.isEmpty)
            phone.openApp()
            #expect(phone.app.radarSound == .voice, "The user has only looked at something else.")
            phone.leaveApp()
            try await phone.wait(3600)
            phone.openApp()
            #expect(phone.app.radarSound == .nothing)
        }
        try phone.killApp()
        try phone.run {
            phone.openApp()
            #expect(phone.app.radarSound == .nothing)
        }
    }

    @Test("knows where the user looks, also if the device lies in the hand")
    func findsDirection() {
        #expect(abs(DeviceAttitude(azimuth: 120, elevation: 10).facing - 120) < 0.001)
        // Whoever looks down at the screen sees the direction at its upper edge.
        #expect(abs(DeviceAttitude(azimuth: 120, elevation: -80).facing - 120) < 0.001)
    }
}
