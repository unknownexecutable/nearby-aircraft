import NearbyAircraftPresentation
import SwiftUI

extension Label where Title == Text, Icon == Image {
    /// No server responds.
    static var noConnection: Self {
        Label("No connection to the aircraft databases", systemImage: "wifi.slash")
    }

    /// The servers respond, but do not know where the aircraft is.
    static var notReceived: Self {
        Label("Not received at the moment", systemImage: "antenna.radiowaves.left.and.right.slash")
    }
}

/// Everything on the screen is a prediction since then.
struct LastReceptionText: View {
    let date: Date

    var body: some View { Text("Last received \(date, format: .relative(presentation: .named))") }
}

/// Says why there are no aircraft around the user yet.
struct SurroundingsPlaceholder: View {
    let surroundings: AppModel.Surroundings

    var body: some View {
        switch surroundings {
        case .loading, .scene: ContentUnavailableView { ProgressView() }
        case .noConnection: ContentUnavailableView { Label.noConnection }
        case .locationDenied:
            ContentUnavailableView {
                Label("The location is turned off", systemImage: "location.slash")
            } description: {
                Text("Allow the location in the Settings app, or choose a place in the settings of this app.")
            } actions: {
                SettingsButton()
            }
        }
    }
}
