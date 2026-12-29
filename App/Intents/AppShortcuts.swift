import AppIntents
import NearbyAircraftCore
import NearbyAircraftPresentation

/// Answers the question "What is flying over me?".
struct ClosestAircraftIntent: AppIntent {
    static let title: LocalizedStringResource = "What Is Flying over Me?"
    static let description = IntentDescription("Names the closest aircraft.")

    @Dependency private var model: AppModel

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog { .result(dialog: "\(await answer())") }

    @MainActor
    private func answer() async -> String {
        switch await model.findClosestAircraft() {
        case .aircraft(let flight?, let isLocationCurrent):
            let units = model.settings.units
            let name = flight.track.name
            let position = "\(units.text(distance: flight.distance)) \(flight.skyPosition.azimuth.compassText)"
            let altitude = units.text(altitude: flight.altitude)
            return isLocationCurrent
                ? String(localized: "It is \(name), \(position) of you. \(altitude).")
                : String(localized: "It is \(name), \(position) of your last known location. \(altitude).")
        case .aircraft(nil, let isLocationCurrent):
            return isLocationCurrent
                ? String(localized: "There is no aircraft near you.")
                : String(localized: "There is no aircraft near your last known location.")
        case .locationDenied:
            return String(localized: "The app needs your location for this. You can allow it in the Settings app.")
        case .locationUnknown: return String(localized: "The app does not know where you are. Please open it once.")
        case .noConnection: return String(localized: "The aircraft databases do not respond.")
        }
    }
}

struct FollowFlightIntent: AppIntent {
    static let title: LocalizedStringResource = "Follow a Flight"
    static let description = IntentDescription("Shows where a flight is until it lands.")
    static let supportedModes: IntentModes = .foreground

    @Parameter(title: "Flight", requestValueDialog: "Which flight?")
    var flight: String

    @Dependency private var model: AppModel

    @MainActor
    func perform() async throws -> some IntentResult {
        guard await model.core.follower.follow(flight) else { throw $flight.needsValueError("Which flight?") }
        return .result()
    }
}

struct NearbyAircraftShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ClosestAircraftIntent(),
            phrases: [
                "What is flying over me in \(.applicationName)", "Ask \(.applicationName) which aircraft that is",
            ],
            shortTitle: "What Is Flying over Me?",
            systemImageName: "airplane"
        )
        AppShortcut(
            intent: FollowFlightIntent(),
            phrases: ["Follow a flight in \(.applicationName)"],
            shortTitle: "Follow a Flight",
            systemImageName: "scope"
        )
    }
}
