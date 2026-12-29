import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

@Suite("Refresh of a widget")
struct RefreshTests {
    private func refresh(_ core: AircraftCore, on device: TestDevice, timeout: Seconds = 20) throws -> SkyScene {
        try device.simulation.run { try await core.refresh(for: .widget, timeout: timeout) }
    }

    @Test("yields everything that the widget shows")
    func refreshes() throws {
        let device = try TestDevice()
        let core = device.makeCore()
        let scene = try refresh(core, on: device)
        #expect(scene.flights.count > 5)
        #expect(scene.runwaySet.runways.count > 10)
        #expect(core.baseMap.value?.missingParts == [])
        #expect(core.spotterLog.today.value.aircraftCount > 3)
        #expect(try device.areDatabasesClosed)
        #expect(device.network.violations.isEmpty)
        #expect(device.errors.value.isEmpty)
    }

    @Test("ends in time, however the servers behave", arguments: SimulatedNetwork.Behavior.allCases)
    func endsInTime(behavior: SimulatedNetwork.Behavior) throws {
        let device = try TestDevice()
        for server in SimulatedNetwork.Server.allCases { device.network[server] = behavior }
        let core = device.makeCore()
        let clock = core.environment.clock
        let start = clock.now
        let scene = try? refresh(core, on: device, timeout: 15)
        #expect(clock.now - start < 15)
        #expect(scene != nil || ![.normal, .slow, .corruptedValues, .late, .emptyLists].contains(behavior))
        #expect(try device.areDatabasesClosed)
        #expect(device.network.violations.isEmpty)
    }

    @Test("ends early enough to close the databases if no server responds")
    func givesUpInTime() throws {
        let device = try TestDevice()
        device.setPositionServers(.unresponsive)
        let core = device.makeCore()
        let start = core.environment.clock.now
        #expect(throws: TimeoutError.self) { try refresh(core, on: device, timeout: 5) }
        #expect((2..<5).contains(core.environment.clock.now - start))
    }

    @Test("waits for the base map and for a second scan only if somebody sees them")
    func answersQuickly() throws {
        let device = try TestDevice()
        device.network[.baseMaps] = .unresponsive
        let core = device.makeCore()
        let start = core.environment.clock.now
        let scene = try device.simulation.run { try await core.refresh(for: .question, timeout: 15) }
        #expect(scene.flights.count > 5)
        #expect(core.environment.clock.now - start < 1)
        #expect(device.positionRequestCount == 1)
        #expect(device.network.requests(to: .baseMaps).isEmpty)
    }

    @Test(
        "asks the other server before it says that there are no aircraft",
        arguments: [SimulatedNetwork.Server.adsbLol, .adsbFi]
    )
    func doubtsEmptyList(server: SimulatedNetwork.Server) throws {
        let device = try TestDevice()
        device.network[server] = .emptyLists
        let core = device.makeCore()
        let scene = try device.simulation.run { try await core.refresh(for: .question, timeout: 15) }
        #expect(scene.flights.count > 5)
    }

    @Test("reports why there is no scene")
    func reportsErrors() throws {
        let device = try TestDevice()
        #expect(throws: LocationError.unknown) { try refresh(device.makeCore(location: .unknown), on: device) }
        #expect(throws: LocationError.denied) { try refresh(device.makeCore(location: .denied), on: device) }
        #expect(device.positionRequestCount == 0)
        device.setPositionServers(.unreachable)
        #expect(throws: FeedError.noResponse) { try refresh(device.makeCore(), on: device) }
    }

    @Test("can happen while the app is open", arguments: 1...5 as ClosedRange<UInt64>)
    func sharesDatabases(seed: UInt64) throws {
        let device = try TestDevice(seed: seed)
        let app = device.makeCore()
        try device.run(app) {
            for round in 0..<6 {
                // The widget starts at a different moment of the app's interval in every round.
                try device.advance(by: Double((seed * 7 + UInt64(round) * 5) % 23) + 0.37)
                #expect(try refresh(device.makeCore(), on: device).flights.count > 5)
            }
        }
        #expect(device.network.violations.isEmpty)
        #expect(device.errors.value.isEmpty)
        #expect(try device.areDatabasesClosed)
    }

    @Test("checks the alerts only in the process that notifies the user")
    func checksAlerts() throws {
        let device = try TestDevice(sky: SimulatedSky(aircraft: []))
        let core = device.makeCore()
        try device.simulation.run {
            try await core.alerts.setRule(AlertRule(name: "All", filter: TrackFilter()))
            _ = try await core.refresh(for: .alerts, timeout: 20)
        }
        device.network.sky = SimulatedSky(count: 5, around: .sanFrancisco, radius: 20, seed: 1)
        _ = try refresh(device.makeCore(), on: device)
        let next = device.makeCore()
        try device.simulation.run {
            await next.alerts.load()
            #expect(next.alerts.alerts.value.isEmpty)
            _ = try await next.refresh(for: .alerts, timeout: 20)
        }
        #expect(!next.alerts.alerts.value.isEmpty)
    }
}
