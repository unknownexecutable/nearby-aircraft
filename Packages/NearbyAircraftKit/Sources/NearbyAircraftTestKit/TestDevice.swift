import Foundation
import NearbyAircraftCore

/// A phone in San Francisco with a simulated clock and network. Every ``makeCore(settings:location:)`` is a new process.
package struct TestDevice: Sendable {
    package let simulation: Simulation
    package let network: SimulatedNetwork
    package let folder: TemporaryFolder
    /// What the engine has logged.
    package let errors = Locked<[String]>([])

    private static let positionServers: [SimulatedNetwork.Server] = [.adsbLol, .adsbFi]

    /// - Parameter sky: The default is random traffic around the user.
    package init(
        seed: UInt64 = 1,
        sky: SimulatedSky = SimulatedSky(count: 60, around: .sanFrancisco, radius: 60, seed: 3)
    ) throws {
        self.init(Simulation(seed: seed), sky, try TemporaryFolder(), seed: seed)
    }

    package init(_ simulation: Simulation, _ sky: SimulatedSky, _ folder: TemporaryFolder, seed: UInt64 = 1) {
        self.simulation = simulation
        network = SimulatedNetwork(simulation.clock, sky: sky, seed: seed)
        self.folder = folder
    }

    package func makeCore(
        settings: CoreSettings = CoreSettings(),
        location: UserLocation = .known(.sanFrancisco)
    ) -> AircraftCore {
        let environment = CoreEnvironment(
            clock: simulation.clock,
            timeZone: .losAngeles,
            executor: simulation.environment.executor
        ) { [errors] message in errors.withLock { $0.append(message) } }
        let core = AircraftCore(
            folder: folder.url,
            cacheFolder: folder.url,
            transport: network,
            settings: settings,
            environment: environment
        )
        core.setLocation(location)
        return core
    }

    /// Keeps the app in the foreground while `body` lets time pass.
    package func run<Result>(_ core: AircraftCore, _ body: () throws -> Result) throws -> Result {
        let task = core.environment.startTask { await core.run() }
        defer { task.cancel() }
        let result = try body()
        task.cancel()
        try simulation.run { await task.value }
        return result
    }

    package func advance(by duration: Seconds) throws { try simulation.advance(by: duration) }

    package var positionRequestCount: Int { Self.positionServers.reduce(0) { $0 + network.requests(to: $1).count } }

    package func setPositionServers(_ behavior: SimulatedNetwork.Behavior) {
        for server in Self.positionServers { network[server] = behavior }
    }

    /// Whether no process has a database open. SQLite deletes the write-ahead log together with the last connection.
    package var areDatabasesClosed: Bool {
        get throws {
            let names = try FileManager.default.contentsOfDirectory(atPath: folder.url.path(percentEncoded: false))
            return names.contains("cache.sqlite") && !names.contains { $0.hasSuffix("-wal") }
        }
    }
}
