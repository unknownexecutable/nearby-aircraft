import AppIntents
import NearbyAircraftPresentation

/// Shows a flight in the Dynamic Island and on the Lock Screen, without opening the app.
struct FollowFlightIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Follow a Flight"
    static let description = IntentDescription("Shows where a flight is until it lands.")

    @Parameter(title: "Flight", requestValueDialog: "Which flight?")
    var flight: String

    @Dependency private var model: AppModel

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let followed = await model.followFlight(flight) else { throw $flight.needsValueError("Which flight?") }
        return .result(dialog: "\(followed.text(model.settings.units))")
    }
}

/// What the user can choose for the Action button, and what Siri and Spotlight offer without any setup.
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
            intent: HeardAircraftIntent(),
            phrases: ["What was that in \(.applicationName)", "Ask \(.applicationName) what I have just heard"],
            shortTitle: "What Was That?",
            systemImageName: "ear"
        )
        AppShortcut(
            intent: SightIntent(),
            phrases: ["Look up with \(.applicationName)"],
            shortTitle: "Look Up",
            systemImageName: "viewfinder"
        )
        AppShortcut(
            intent: FollowFlightIntent(),
            phrases: ["Follow a flight in \(.applicationName)"],
            shortTitle: "Follow a Flight",
            systemImageName: "scope"
        )
    }
}
