import NearbyAircraftPresentation
import SwiftUI

extension View {
    /// Shows what is worth telling the user right now, and what has not worked. Pages and the sight lie above the tabs, so all of
    /// them need it.
    ///
    /// - Parameter isOnTop: Whether nothing lies above the view. Otherwise, iOS could not show an alert.
    func showsMessages(isOnTop: Bool = true) -> some View { modifier(Messages(isOnTop: isOnTop)) }
}

private struct Messages: ViewModifier {
    let isOnTop: Bool
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        @Bindable var model = model
        @Bindable var photos = model.photos
        content
            .overlay(alignment: .top) {
                if let announcement = model.announcement { AnnouncementView(announcement: announcement) }
            }
            .animation(.smooth, value: model.announcement?.id)
            .alert(
                "That did not work",
                isPresented: isOnTop ? $model.problem.isPresented : .constant(false),
                presenting: model.problem
            ) { _ in
                Button("OK") {}
            } message: {
                Text($0.text)
            }
            .alert(
                "That did not work",
                isPresented: isOnTop ? $photos.failure.isPresented : .constant(false),
                presenting: photos.failure
            ) { _ in
                Button("OK") {}
            } message: {
                Text($0.text)
            }
    }
}

extension AppModel.Problem {
    var text: LocalizedStringResource {
        switch self {
        case .notInView: "The aircraft is not in view any more."
        case .sightingNotStored: "The aircraft could not be added to your collection. Maybe there is no space left."
        case .changeNotStored: "The app will forget this change when you close it. Maybe there is no space left."
        case .visitingFriend: "During the call, the app only knows what flies above your friend."
        case .scopeNotShown: "Your radar could not be shown to the others."
        }
    }
}

extension PhotoFailure {
    fileprivate var text: LocalizedStringResource {
        switch self {
        case .notTaken: "The photo could not be taken."
        case .notStored: "The photo could not be stored. Maybe there is no space left."
        case .notInLibrary: "Your photo library has not accepted the photo. It stays in this app for now."
        }
    }
}
