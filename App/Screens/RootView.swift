import Accessibility
import NearbyAircraftPresentation
import SwiftUI
import UIKit

struct RootView: View {
    @Environment(AppModel.self) private var model
    /// What lies above the tabs. After the model has changed, iOS needs a moment to close it.
    @State private var cover: Cover?

    private enum Cover {
        case page
        case sight
    }

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.tab) {
            Tab("Radar", systemImage: "scope", value: AppModel.Tab.radar) {
                if model.isMapShown { MapScreen() } else { ScopeScreen() }
            }
            Tab("Today", systemImage: "sun.horizon", value: AppModel.Tab.today) { TodayScreen() }
            Tab("Collection", systemImage: "square.grid.2x2", value: AppModel.Tab.collection) { CollectionScreen() }
            Tab("Friends", systemImage: "person.2", value: AppModel.Tab.friends) { FriendsScreen() }
            Tab(value: AppModel.Tab.search, role: .search) { SearchScreen() }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .toggleStyle(.inkSwitch)
        .showsMessages(isOnTop: model.page == nil && !model.isSightShown)
        .sensoryFeedback(.selection, trigger: model.announcement?.id) { _, new in new != nil }
        .onChange(of: model.announcement?.id) {
            guard let announcement = model.announcement else { return }
            let texts = [model.title(of: announcement), model.detail(of: announcement)].map(String.init(inflecting:))
            AccessibilityNotification.Announcement(texts.joined(separator: ". ")).post()
        }
        // Each of them waits until the other one is closed, because iOS cannot show both.
        .sheet(item: cover == .sight ? .constant(nil) : $model.page, onDismiss: { cover = nil }) { page in
            PageView(page: page).id(page).toggleStyle(.inkSwitch).showsMessages().onAppear { cover = .page }
        }
        .fullScreenCover(
            isPresented: cover == .page ? .constant(false) : $model.isSightShown,
            onDismiss: { cover = nil }
        ) {
            SightScreen().onAppear { cover = .sight }
        }
        .fullScreenCover(isPresented: .constant(!model.hasFinishedWelcome)) { WelcomeScreen() }
        // Also for everything that lies above the tabs. Only the closest aircraft has a color.
        .tint(Color(.ink))
        .onChange(of: model.settings.keepsScreenOn, initial: true) {
            UIApplication.shared.isIdleTimerDisabled = model.settings.keepsScreenOn
        }
    }
}

private struct PageView: View {
    let page: AppModel.Page

    var body: some View {
        switch page {
        case .aircraft(let address): FlightDetailsScreen(address: address)
        case .airport(let airport): AirportScreen(airport: airport)
        case .mapFilter: FilterScreen()
        case .recordings: RecordingsScreen()
        case .card(let type): CardScreen(type: type)
        case .sighting(let sighting, let senders): SightingScreen(sighting: sighting, senders: senders)
        case .dayPicture: DayPictureScreen()
        case .photos: PhotosScreen()
        case .sounds: SoundScreen()
        case .upperAir: UpperAirScreen()
        case .invitation: InvitationScreen()
        case .alerts: AlertsScreen()
        case .settings: SettingsScreen()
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
            Button(action: model.finishWelcome) { Text.onInk("Continue") }.buttonStyle(.glassProminent)
        }
    }
}

extension Text {
    /// For a prominent button. iOS would write in white on it, although it is almost white itself.
    static func onInk(_ text: LocalizedStringKey) -> Text { Text(text).foregroundStyle(Color(.background)) }
}

/// A switch with a darker track, because the knob is white.
struct InkSwitchStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Toggle(configuration).toggleStyle(.switch).tint(Color(.dimmedInk))
    }
}

extension ToggleStyle where Self == InkSwitchStyle {
    static var inkSwitch: InkSwitchStyle { InkSwitchStyle() }
}
