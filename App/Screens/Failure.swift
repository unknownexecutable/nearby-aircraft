import OSLog
import SwiftUI

/// Something that the user wanted and that did not work.
struct Failure {
    let message: LocalizedStringResource

    init(_ message: LocalizedStringResource, _ error: any Error) {
        self.message = message
        Logger.app.error(
            "\(String(localized: message), privacy: .public) \(String(describing: error), privacy: .public)"
        )
    }
}

extension View {
    /// Tells the user about a failure, and then forgets it.
    func alert(for failure: Binding<Failure?>) -> some View {
        alert("That did not work", isPresented: failure.isPresented, presenting: failure.wrappedValue) { _ in
            Button("OK") {}
        } message: { failure in
            Text(failure.message)
        }
    }
}

extension Optional {
    /// For the binding of an alert that shows the value. When the user closes the alert, the value becomes `nil`.
    var isPresented: Bool {
        get { self != nil }
        set { if !newValue { self = nil } }
    }
}
