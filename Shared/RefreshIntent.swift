import AppIntents
import WidgetKit

/// Loads new traffic for the widgets. They have a button for it, and so does Control Center.
struct RefreshIntent: AppIntent {
    static let title: LocalizedStringResource = "Refresh the Widgets"
    static let description = IntentDescription("Loads the aircraft around you.")

    func perform() throws -> some IntentResult {
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}
