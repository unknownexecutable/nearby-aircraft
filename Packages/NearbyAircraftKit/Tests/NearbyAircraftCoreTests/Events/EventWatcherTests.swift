import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

@Suite("Event watcher")
struct EventWatcherTests {
    private let device: TestDevice
    private let helicopter = SimulatedAircraft(
        address: .test,
        callsign: "N1PD",
        type: "AS50",
        start: .sanFrancisco,
        heading: 0,
        groundSpeed: 60,
        altitude: 1500,
        turnRate: 5
    )

    init() throws { device = try TestDevice(sky: SimulatedSky(aircraft: [])) }

    private func events(_ core: AircraftCore) -> [SkyEvent] { core.events.events.value }

    @Test("publishes an event while it goes on, and remembers it when it is over")
    func followsEvents() throws {
        device.network.sky.aircraft = [helicopter]
        let core = device.makeCore()
        try device.run(core) {
            try device.advance(by: 100)
            #expect(events(core).isEmpty)
            try device.advance(by: 60)
            let event = try #require(events(core).first)
            #expect(event.kind == .circling)
            #expect(event.aircraft.map(\.name) == ["N1PD"])
            #expect(!event.isOver)

            try device.advance(by: 120)
            #expect(events(core).map(\.id) == [event.id])
            #expect(events(core)[0].start == event.start)
            #expect(events(core)[0].end > event.end)

            device.network.sky.aircraft[0].turnRate = 0
            device.network.sky.aircraft[0].groundSpeed = 120
            try device.advance(by: 300)
            #expect(events(core).map(\.id) == [event.id])
            #expect(events(core)[0].isOver)
        }
    }

    @Test("continues an event if the aircraft comes back after a few minutes")
    func continuesInterruptedEvents() throws {
        device.network.sky.aircraft = [helicopter]
        let core = device.makeCore()
        try device.run(core) {
            try device.advance(by: 160)
            let event = try #require(events(core).first)
            device.network.sky.aircraft = []
            try device.advance(by: 270)
            #expect(events(core).map(\.isOver) == [true])
            device.network.sky.aircraft = [helicopter]
            try device.advance(by: 160)
            #expect(events(core).map(\.id) == [event.id])
            #expect(events(core).map(\.isOver) == [false])
        }
    }

    @Test("waits a minute before it reports an emergency, because crews pass its code while they select another one")
    func confirmsEmergencies() throws {
        var airliner = helicopter
        (airliner.type, airliner.groundSpeed, airliner.altitude, airliner.turnRate) = ("B738", 400, 30_000, 0)
        device.network.sky.aircraft = [airliner]
        let core = device.makeCore()
        try device.run(core) {
            try device.advance(by: 60)
            device.network.sky.aircraft[0].squawk = .emergency
            try device.advance(by: 40)
            #expect(events(core).isEmpty)
            device.network.sky.aircraft[0].squawk = Squawk("1234") ?? .emergency
            try device.advance(by: 100)
            #expect(events(core).isEmpty)
            device.network.sky.aircraft[0].squawk = .radioFailure
            try device.advance(by: 100)
            let event = try #require(events(core).first)
            #expect(event.kind == .distress)
            #expect(event.squawk == .radioFailure)

            // For some minutes, no station receives the aircraft.
            airliner = device.network.sky.aircraft[0]
            device.network.sky.aircraft = []
            try device.advance(by: 400)
            device.network.sky.aircraft = [airliner]
            try device.advance(by: 60)
            #expect(events(core).map(\.id) == [event.id])
            #expect(events(core).map(\.isOver) == [false])
        }
    }

    @Test("still knows the events after a restart, until the user erases the recording")
    func storesEvents() throws {
        device.network.sky.aircraft = [helicopter]
        let first = device.makeCore()
        try device.run(first) { try device.advance(by: 160) }
        let event = try #require(events(first).first)

        device.network.sky.aircraft = []
        let second = device.makeCore()
        try device.run(second) {
            try device.advance(by: 5)
            #expect(events(second).map(\.id) == [event.id])
            try device.advance(by: 300)
            #expect(events(second).map(\.isOver) == [true])
            try device.simulation.run { try await second.eraseRecording() }
            #expect(events(second).isEmpty)
        }
        let third = device.makeCore()
        try device.run(third) { try device.advance(by: 5) }
        #expect(events(third).isEmpty)
    }

    @Test("stores nothing if the user does not want a recording")
    func respectsSettings() throws {
        var settings = CoreSettings()
        settings.recordedHours = 0
        device.network.sky.aircraft = [helicopter]
        let first = device.makeCore(settings: settings)
        try device.run(first) {
            try device.advance(by: 160)
            #expect(events(first).count == 1)
        }
        let second = device.makeCore()
        try device.run(second) { try device.advance(by: 5) }
        #expect(events(second).isEmpty)
    }

    @Test("forgets the events as soon as the user withdraws the location")
    func deletesEventsWithLocation() throws {
        device.network.sky.aircraft = [helicopter]
        let first = device.makeCore()
        try device.run(first) { try device.advance(by: 160) }
        #expect(events(first).count == 1)
        let second = device.makeCore(location: .denied)
        try device.run(second) { try device.advance(by: 5) }
        #expect(events(second).isEmpty)
    }
}
