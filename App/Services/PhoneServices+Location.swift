import CoreLocation
import NearbyAircraftCore
import OSLog

extension PhoneServices {
    var isLocationDenied: Bool { UserLocation.isDenied }

    var isLocationApproximate: Bool { CLLocationManager().accuracyAuthorization == .reducedAccuracy }

    func observeLocation(_ onChange: (UserLocation) -> Void) async {
        // While the session exists, iOS asks the user for the permission if necessary.
        let session = CLServiceSession(authorization: .whenInUse)
        defer { session.invalidate() }
        do {
            for try await update in CLLocationUpdate.liveUpdates() {
                if let location = UserLocation(update) { onChange(location) }
            }
        } catch {
            // It is cancelled when the user leaves the app.
            guard !Task.isCancelled else { return }
            Logger.app.error(
                "There are no more updates of the location: \(String(describing: error), privacy: .public)"
            )
        }
    }

    func currentLocation(timeout: Seconds) async -> UserLocation { await UserLocation.current(timeout: timeout) }
}
