import SwiftUI

extension View {
    /// Runs while the view is visible and the app is not in the background. `task` would continue there and use the databases,
    /// for which iOS can terminate the app.
    func foregroundTask(_ action: @escaping @MainActor @Sendable () async -> Void) -> some View {
        modifier(ForegroundTask(action: action))
    }
}

private struct ForegroundTask: ViewModifier {
    let action: @MainActor @Sendable () async -> Void
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content.task(id: scenePhase == .background) {
            if scenePhase != .background { await action() }
        }
    }
}
