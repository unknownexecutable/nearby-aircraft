import SwiftUI
import UIKit

/// Opens the page in the Settings app on which the user can change what they allow.
struct SettingsButton: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        Button("Open Settings") {
            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
        }
    }
}
