import SwiftUI
import WidgetKit

@main
struct NearbyAircraftWidgets: WidgetBundle {
    var body: some Widget {
        RadarWidget()
        FlightActivityWidget()
        RefreshControl()
    }
}

/// Refreshes the widgets from Control Center, the Lock Screen or the Action button.
struct RefreshControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "refresh") {
            ControlWidgetButton(action: RefreshIntent()) { Label("Refresh the aircraft", systemImage: "airplane") }
        }
        .displayName("Refresh the aircraft")
    }
}
