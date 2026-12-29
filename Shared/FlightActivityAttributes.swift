import ActivityKit
import NearbyAircraftCore
import NearbyAircraftPresentation

/// The Live Activity of the followed flight. The app updates it, and the widget extension draws it.
struct FlightActivityAttributes: ActivityAttributes {
    typealias ContentState = FlightActivityContent

    let address: AircraftAddress
}
