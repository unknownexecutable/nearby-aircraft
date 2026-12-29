import AppIntents
import NearbyAircraftCore
import NearbyAircraftPresentation
import SwiftUI

@main
struct NearbyAircraftApp: App {
    @State private var model: AppModel
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let model = AppModel(services: PhoneServices(), makeCore: AircraftCore.make)
        _model = State(initialValue: model)
        AppDependencyManager.shared.add(dependency: model)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .onOpenURL { model.open($0) }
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
