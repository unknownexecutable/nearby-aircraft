import AppIntents
import NearbyAircraftPresentation

/// The button of the Live Activity. iOS runs it in the app, not in the widget extension.
struct StopFollowingIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Stop Following"
    static let isDiscoverable = false

    @Dependency private var model: AppModel

    @MainActor
    func perform() async throws -> some IntentResult {
        await model.stopFollowing()
        return .result()
    }
}
