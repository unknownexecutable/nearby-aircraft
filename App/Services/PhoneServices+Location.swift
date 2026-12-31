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
        let locations = UserLocation.updates { error in
            Logger.app.error(
                "There are no more updates of the location: \(String(describing: error), privacy: .public)"
            )
        }
        for await location in locations { onChange(location) }
    }

    func currentLocation(timeout: Seconds) async -> UserLocation { await UserLocation.current(timeout: timeout) }
}
