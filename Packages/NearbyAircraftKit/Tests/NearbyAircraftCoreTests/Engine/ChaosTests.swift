import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

/// Does everything that users, servers and iOS can do, in random order.
@Suite("Chaos")
struct ChaosTests {
    /// Set `CHAOS_SEEDS` to search for rare mistakes, for example for a whole night.
    private static let seedCount = ProcessInfo.processInfo.environment["CHAOS_SEEDS"].flatMap(UInt64.init) ?? 3

    @Test("the engine keeps to the limits of the servers and always recovers", arguments: 1...Self.seedCount)
    func survives(seed: UInt64) throws {
        var random = SeededGenerator(seed: seed)
        let device = try TestDevice(seed: seed)
        var core = device.makeCore()
        var hasBeenKilled = false
        for _ in 0..<8 {
            let task = core.environment.startTask { [core] in await core.run() }
            for _ in 0..<Int.random(in: 1...12, using: &random) {
                try causeRandomEvent(on: device, core, &random)
                try device.advance(by: 60 * pow(.random(in: 0...1, using: &random), 3))
            }
            if Double.random(in: 0...1, using: &random) < 0.2 {
                device.simulation.killAllTasks()
                core = device.makeCore()
                hasBeenKilled = true
            } else {
                task.cancel()
                try device.simulation.run { await task.value }
                // A process that is killed leaves its databases open here, but not on a real device.
                #expect(try hasBeenKilled || device.areDatabasesClosed)
            }
            try causeRandomEvent(on: device, core, &random)
            // The user has to leave the app to change the clock.
            device.simulation.clock.error = [0, 0, 7200, -86_400].randomElement(using: &random) ?? 0
            try device.advance(by: 2 + 20_000 * pow(.random(in: 0...1, using: &random), 8))
        }
        try expectRecovery(of: device, core)
    }

    private func expectRecovery(of device: TestDevice, _ core: AircraftCore) throws {
        for server in SimulatedNetwork.Server.allCases { device.network[server] = .normal }
        core.setSettings(CoreSettings())
        core.setLocation(.known(.sanFrancisco))
        core.setDataUsage(.unrestricted)
        try device.run(core) {
            // A server that has refused a request is left alone for up to 15 minutes.
            try device.advance(by: 1000)
            #expect(core.surroundingsCoverage.value == .complete)
            let scene = try #require(core.scene.value)
            #expect(core.environment.clock.now - scene.timestamp < 15)
            #expect(scene.flights.count > 3)
        }
        #expect(device.network.violations == [])
        // The servers send nonsense, which is worth a message, but nothing else goes wrong.
        #expect(device.errors.value.filter { !$0.contains("sent an invalid response") } == [])
    }

    private func causeRandomEvent(
        on device: TestDevice,
        _ core: AircraftCore,
        _ random: inout SeededGenerator
    ) throws {
        let simulation = device.simulation
        let location = Coordinate(
            clampingLatitude: 37.77 + .random(in: -0.5...0.5, using: &random),
            longitude: -122.42 + .random(in: -0.5...0.5, using: &random)
        )
        switch Int.random(in: 0..<15, using: &random) {
        case 0...3:
            let server = SimulatedNetwork.Server.allCases.randomElement(using: &random) ?? .adsbFi
            device.network[server] = SimulatedNetwork.Behavior.allCases.randomElement(using: &random) ?? .normal
        case 4: for server in SimulatedNetwork.Server.allCases { device.network[server] = .normal }
        case 5, 6: core.setLocation(.known(location))
        case 7: core.setLocation([.unknown, .denied].randomElement(using: &random) ?? .denied)
        case 8:
            var settings = CoreSettings()
            settings.radius = Int.random(in: 5...100, using: &random)
            settings.includesGroundTraffic = Bool.random(using: &random)
            settings.recordedHours = [0, 1, 24].randomElement(using: &random) ?? 24
            settings.receiverAddress = Bool.random(using: &random) ? "raspberrypi.local" : ""
            core.setSettings(settings)
        case 9: core.setMapRequest(nil)
        case 10:
            let zoom = exp2(Double.random(in: 2...11, using: &random))
            let size = CGSize(width: 400, height: 800)
            core.setMapRequest(MapRequest(viewport: MapViewport(center: location, pointsPerDegree: zoom, size: size)))
        case 11: core.setDataUsage([.unrestricted, .reduced, .minimal].randomElement(using: &random) ?? .minimal)
        case 12:
            let widget = device.makeCore(location: .known(location))
            _ = try? simulation.run { try await widget.refresh(for: .widget, timeout: 20) }
        case 13:
            let text = ["SWA535", "N100AB", "7700", "ZZZ999"].randomElement(using: &random) ?? ""
            try simulation.run {
                try await core.follower.follow(text)
                _ = try? await core.searchWorldwide(text)
            }
        default: try simulation.run { await core.deviceDidConnect() }
        }
    }
}
