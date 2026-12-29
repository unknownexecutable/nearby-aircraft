import NearbyAircraftPresentation
import SwiftUI
import UIKit

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.tab) {
            Tab("Map", systemImage: "map", value: AppModel.Tab.map) { MapScreen() }
            Tab("Nearby", systemImage: "airplane", value: AppModel.Tab.nearby) { NearbyScreen() }
            Tab("Alerts", systemImage: "bell", value: AppModel.Tab.alerts) { AlertsScreen() }
            Tab("Log", systemImage: "book", value: AppModel.Tab.log) { SpotterLogScreen() }
            Tab(value: AppModel.Tab.search, role: .search) { SearchScreen() }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .sheet(item: $model.page) { page in
            switch page {
            case .aircraft(let address): FlightDetailsScreen(address: address)
            case .airport(let airport): AirportScreen(airport: airport)
            case .settings: SettingsScreen()
            }
        }
        .fullScreenCover(isPresented: .constant(!model.hasFinishedWelcome)) { WelcomeScreen() }
        .onChange(of: model.settings.keepsScreenOn, initial: true) {
            UIApplication.shared.isIdleTimerDisabled = model.settings.keepsScreenOn
        }
    }
}

struct WelcomeScreen: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ContentUnavailableView {
            Label("Nearby Aircraft", systemImage: "airplane")
        } description: {
            Text(
                """
                See which aircraft fly around you. For this, the app needs your location. It is rounded to about half a mile \
                before it is sent to the aircraft databases.
                """
            )
        } actions: {
            Button("Continue", action: model.finishWelcome).buttonStyle(.glassProminent)
        }
    }
}
