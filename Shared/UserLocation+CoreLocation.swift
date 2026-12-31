import CoreLocation
import NearbyAircraftCore

extension UserLocation {
    /// Whether the user or a restriction of the device forbids the app to use the location.
    static var isDenied: Bool { [.denied, .restricted].contains(CLLocationManager().authorizationStatus) }

    /// Returns `nil` for an update without any news, for example while iOS is asking the user for permission.
    init?(_ update: CLLocationUpdate) {
        if update.authorizationDenied || update.authorizationDeniedGlobally || update.authorizationRestricted {
            self = .denied
        } else if let location = update.location?.coordinate,
            let coordinate = Coordinate(latitude: location.latitude, longitude: location.longitude)
        {
            self = .known(coordinate)
        } else {
            return nil
        }
    }

    /// The location now and after every change.
    ///
    /// - Parameter onError: Is called if iOS reports no more locations.
    static func updates(onError: @escaping @Sendable (any Error) -> Void) -> AsyncStream<UserLocation> {
        AsyncStream(from: { CLLocationUpdate.liveUpdates().compactMap { UserLocation($0) } }, onError: onError)
    }

    /// Determines the location once. Returns ``unknown`` if it takes too long.
    static func current(timeout: Seconds) async -> UserLocation {
        let location = try? await CoreEnvironment().withTimeout(timeout) {
            // After an error, the location is unknown, too.
            await updates(onError: { _ in }).first { _ in true }
        }
        return location ?? .unknown
    }
}
