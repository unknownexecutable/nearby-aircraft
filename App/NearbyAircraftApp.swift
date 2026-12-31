import AppIntents
import LockedCameraCapture
import NearbyAircraftCore
import NearbyAircraftPresentation
import SwiftUI

@main
struct NearbyAircraftApp: App {
    @UIApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var model: AppModel
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let model = AppModel(services: PhoneServices.shared, makeCore: AircraftCore.make)
        _model = State(initialValue: model)
        AppDependencyManager.shared.add(dependency: model)
        let sightOpener = SightOpener { model.open(.sight(nil)) }
        AppDependencyManager.shared.add(dependency: sightOpener)
        Task { await PhoneServices.shared.observeScopeCalls() }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .onOpenURL { model.open($0) }
                // The user wants to know which aircraft is on a picture from the Lock Screen.
                .onContinueUserActivity(NSUserActivityTypeLockedCameraCapture) { _ in model.open(.photos) }
        }
        .onChange(of: scenePhase, initial: true) {
            switch scenePhase {
            case .active: model.enterForeground()
            case .background: model.enterBackground()
            default: break
            }
        }
        .backgroundTask(.appRefresh(PhoneServices.refreshTaskIdentifier)) { [model] in
            await model.refreshInBackground()
        }
    }
}
