import AppIntents
import WidgetKit

/// Loads new traffic for the widgets, which have a button for it.
struct RefreshIntent: AppIntent {
    static let title: LocalizedStringResource = "Refresh the Widgets"
    static let description = IntentDescription("Loads the aircraft around you.")

    func perform() throws -> some IntentResult {
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}
