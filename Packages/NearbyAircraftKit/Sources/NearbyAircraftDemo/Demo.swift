import Foundation
import NearbyAircraftCore
import NearbyAircraftPresentation
import NearbyAircraftTestKit

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The app after some weeks of use, with simulated traffic, a collection and three friends. It shows what every page looks like
/// when there is something on it.
@MainActor
public final class Demo {
    public let model: AppModel
    private let services: DemoServices

    /// What the Live Activity of the followed flight shows.
    public var activity: FlightActivityContent? { services.activity }

    /// Lives through the last weeks, which takes some seconds, and creates the app.
    ///
    /// - Parameters:
    ///   - picture: What the camera takes.
    ///   - mapServer: Where the shores and roads around the user come from. They are always the same.
    public init(picture: Data, mapServer: any HTTPTransport) async throws {
        let (folder, friends) = try await Self.prepare()
        services = DemoServices(in: folder, picture: picture, friends: friends)
        let clock = SystemClock()
        let servers = SimulatedNetwork(clock, sky: try .demo(at: clock.date, seed: 0))
        servers.routes[SimulatedSky.followedFlight.string] = ["ORD", "HNL"]
        let transport = DemoTransport(servers: servers, mapServer: mapServer)
        model = AppModel(services: services) { settings in
            AircraftCore(
                folder: folder.url,
                cacheFolder: folder.url,
                transport: transport,
                settings: settings.core,
                environment: CoreEnvironment(clock: clock, timeZone: .autoupdatingCurrent)
            )
        }
        services.model = model
        await model.friends.join(as: "Robin")
        _ = await model.followFlight(SimulatedSky.followedFlight.string)
    }

    /// Returns the folder with everything that the app has stored until now, and what the friends share.
    private nonisolated static func prepare() async throws -> (folder: TemporaryFolder, friends: [Data]) {
        let (folder, now) = (try TemporaryFolder(), Date.now)
        var friends = try [("Mia", 12, 200), ("Jonas", 5, 300), ("Sam", 3, 400)].map { name, dayCount, seed in
            try profile(of: name, dayCount: dayCount, before: now, seed: seed)
        }
        // Modesto, Seattle and Fresno.
        for (index, place) in [LocalPoint(x: 70, y: -8), LocalPoint(x: -20, y: 590), LocalPoint(x: 124, y: -62)]
            .enumerated()
        {
            friends[index].place = LocalProjection(center: .sanFrancisco).coordinate(of: place)
        }
        friends[0].handoffs = [SimulatedSky.handoff(to: "robin", at: now)]
        let days = (0...40).filter { $0 < 9 || $0.isMultiple(of: 3) }
        try collect(on: days, before: now, in: folder, sightingCount: 3, seed: 100)
        // All of that has taken some seconds.
        try receive(until: .now, in: folder)
        // The empty map of the simulated server must not remain.
        try FileManager.default.removeItem(at: folder.url.appending(path: "cache.sqlite"))
        return (folder, try friends.map { try JSONEncoder().encode($0) })
    }

    /// Opens the app on some days before a date, and adds some of what is in view to the collection.
    ///
    /// - Returns: The engine of the last day.
    @discardableResult
    private nonisolated static func collect(
        on days: [Int],
        before end: Date,
        in folder: TemporaryFolder,
        sightingCount: Int,
        seed: UInt64
    ) throws -> (device: TestDevice, core: AircraftCore)? {
        var last: (TestDevice, AircraftCore)?
        for day in days.sorted(by: >) {
            // Even today, that was before the last minutes.
            let start = end - Double(day) * 86_400 - 3600
            let device = TestDevice(Simulation(start: start), try .demo(at: start, seed: seed + UInt64(day)), folder)
            let core = device.makeCore()
            try device.simulation.run {
                let scene = try await core.refresh(for: .question, timeout: 15)
                let now = core.environment.clock.now
                for flight in scene.flights.filter({ scene.isInView($0, at: now) }).prefix(sightingCount) {
                    _ = try await core.addSighting(of: flight.track.address)
                }
            }
            last = (device, core)
        }
        return last
    }

    /// Lets the app run for the last minutes, so that there are paths, events, alerts and a recording.
    private nonisolated static func receive(until end: Date, in folder: TemporaryFolder) throws {
        let duration: Seconds = 1500
        let device = TestDevice(Simulation(start: end - duration), try .demo(at: end, seed: 0), folder)
        let core = device.makeCore()
        // With fewer requests, the paths look the same, and the demo starts sooner.
        core.setDataUsage(.minimal)
        try device.simulation.run {
            try await core.alerts.setRule(AlertRule(name: "Close to me", filter: TrackFilter(), maximumDistance: 5))
            var military = TrackFilter()
            military.groups = [.military]
            try await core.alerts.setRule(AlertRule(name: "Military aircraft", filter: military))
        }
        try device.run(core) {
            try device.advance(by: duration - 120)
            core.setDataUsage(.unrestricted)
            try device.advance(by: 120)
        }
    }

    private nonisolated static func profile(
        of name: String,
        dayCount: Int,
        before now: Date,
        seed: UInt64
    ) throws -> FriendProfile {
        guard
            let (device, core) = try collect(
                on: Array(0..<dayCount),
                before: now,
                in: TemporaryFolder(),
                sightingCount: 5,
                seed: seed
            )
        else { throw CocoaError(.fileNoSuchFile) }
        let profile = try device.simulation.run {
            await core.profile(name.lowercased(), on: UUID(), name: name, sharesPlace: true)
        }
        guard let profile else { throw CocoaError(.fileReadCorruptFile) }
        return profile
    }
}

private struct DemoTransport: HTTPTransport {
    let servers: SimulatedNetwork
    let mapServer: any HTTPTransport

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        request.url?.host() == SimulatedNetwork.Server.baseMaps.rawValue
            ? try await mapServer.data(for: request) : try await servers.data(for: request)
    }
}
