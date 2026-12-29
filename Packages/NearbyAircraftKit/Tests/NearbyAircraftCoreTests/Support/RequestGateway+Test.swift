import NearbyAircraftTestKit

@testable import NearbyAircraftCore

extension RequestGateway {
    /// - Parameter folder: Gateways with the same folder count their requests together, like an app and its widgets.
    init(
        _ transport: any HTTPTransport,
        in folder: TemporaryFolder,
        file: String = "cache.sqlite",
        _ environment: CoreEnvironment
    ) {
        let cache = Database(
            path: folder.path(file),
            schema: [SQLiteConnection.gatewayTables],
            executor: environment.executor
        )
        self.init(transport: transport, environment: environment, cache: cache)
    }
}
