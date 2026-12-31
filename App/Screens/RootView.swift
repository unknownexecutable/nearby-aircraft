import Accessibility
import NearbyAircraftPresentation
import SwiftUI
import UIKit

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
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
                RadarTab()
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
        .sensoryFeedback(.selection, trigger: model.tab)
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
        .overlay {
            if !model.hasFinishedWelcome {
                WelcomeScreen()
                    .transition(OpeningTransition(center: model.scope.center, reducesMotion: reducesMotion))
            }
        }
        // Also for everything that lies above the tabs. Colors belong to the drawings, not to the controls.
        .tint(Color(.ink))
        .onChange(of: model.settings.keepsScreenOn, initial: true) {
            UIApplication.shared.isIdleTimerDisabled = model.settings.keepsScreenOn
        }
    }
}

/// The radar, and the map below it.
private struct RadarTab: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    var body: some View {
        ZStack {
            if model.isMapShown {
                MapScreen().transition(.opacity)
            } else {
                ScopeScreen()
                    .transition(OpeningTransition(center: model.scope.center, reducesMotion: reducesMotion))
                    .zIndex(1)
            }
        }
        .animation(.smooth(duration: 0.7), value: model.isMapShown)
        .sensoryFeedback(.impact(flexibility: .soft), trigger: model.isMapShown)
        // The buttons on the map are in the places that they have on the radar, also after the user has turned the device.
        .onGeometryChange(for: ScopeLayout.Screen.self) { geometry in
            let insets = geometry.safeAreaInsets
            return ScopeLayout.Screen(
                size: CGSize(
                    width: geometry.size.width + insets.leading + insets.trailing,
                    height: geometry.size.height + insets.top + insets.bottom
                ),
                topInset: insets.top,
                bottomInset: insets.bottom,
                sideInset: max(insets.leading, insets.trailing)
            )
        } action: {
            model.scope.resize(to: $0)
        }
    }
}

private struct PageView: View {
    let page: AppModel.Page
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        content
            .presentationDetents(page.detents)
            // Several pages have a toggle that needs the permission.
            .alert("Notifications are turned off", isPresented: $model.isNotificationPermissionMissing) {
                SettingsButton()
                Button("OK", role: .cancel) {}
            } message: {
                Text("Allow them in the Settings app.")
            }
    }

    @ViewBuilder
    private var content: some View {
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
        case .spaceStation: SpaceStationScreen()
        case .invitation: InvitationScreen()
        case .alerts: AlertsScreen()
        case .settings: SettingsScreen()
        }
    }
}

extension AppModel.Page {
    /// How high the sheet can be. Those that belong to something on the radar or on the map leave half of it visible.
    fileprivate var detents: Set<PresentationDetent> {
        switch self {
        case .aircraft, .airport, .mapFilter, .recordings: [.medium, .large]
        case .invitation: [.fraction(0.72), .large]
        case .card, .sighting, .dayPicture, .photos, .sounds, .upperAir, .spaceStation, .alerts, .settings: [.large]
        }
    }

    /// Whether nothing of the tabs is visible.
    var coversTabs: Bool { detents == [.large] }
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
