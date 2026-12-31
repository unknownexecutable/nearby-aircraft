import SwiftUI
import WidgetKit

@main
struct NearbyAircraftWidgets: WidgetBundle {
    var body: some Widget {
        RadarWidget()
        FlightActivityWidget()
        RadarControl()
        SightControl()
        SoundControl()
    }
}

// The user can put these buttons into Control Center, on the Lock Screen or on the Action button.

struct RadarControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "radar-control") {
            ControlWidgetButton(action: OpenPlaceIntent(.radar)) { Label("Radar", systemImage: "scope") }
        }
        .displayName("Radar")
    }
}

/// Also works while the device is locked.
struct SightControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "sight-control") {
            ControlWidgetButton(action: SightIntent()) { Label("Look up", systemImage: "viewfinder") }
        }
        .displayName("Look up")
    }
}

struct SoundControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "sound-control") {
            ControlWidgetButton(action: OpenPlaceIntent(.sounds)) { Label("What was that?", systemImage: "ear") }
        }
        .displayName("What was that?")
    }
}
