import ActivityKit
import Foundation
import NearbyAircraftCore
import NearbyAircraftPresentation
import OSLog

extension PhoneServices {
    /// The Live Activities that the app can still update.
    private nonisolated static var activities: [Activity<FlightActivityAttributes>] {
        Activity<FlightActivityAttributes>.activities.filter { [.active, .stale].contains($0.activityState) }
    }

    var liveActivities: [AircraftAddress] { Self.activities.map(\.attributes.address) }

    func startLiveActivity(for aircraft: AircraftAddress, _ content: FlightActivityContent) -> Bool {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return false }
        do {
            let attributes = FlightActivityAttributes(address: aircraft)
            _ = try Activity.request(attributes: attributes, content: ActivityContent(content))
            Task { await Self.removeEndedActivities() }
            return true
        } catch {
            Logger.app.notice("The Live Activity cannot be started: \(String(describing: error), privacy: .public)")
            return false
        }
    }

    /// iOS ends an activity after eight hours, but it stays on the Lock Screen for some time.
    private nonisolated static func removeEndedActivities() async {
        for activity in Activity<FlightActivityAttributes>.activities where activity.activityState == .ended {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }

    nonisolated func updateLiveActivity(for aircraft: AircraftAddress, _ content: FlightActivityContent) async {
        for activity in Self.activities where activity.attributes.address == aircraft {
            await activity.update(ActivityContent(content))
        }
    }

    nonisolated func endLiveActivity(for aircraft: AircraftAddress, _ content: FlightActivityContent?) async {
        for activity in Self.activities where activity.attributes.address == aircraft {
            await activity.end(
                content.map { ActivityContent($0) },
                dismissalPolicy: content == nil ? .immediate : .default
            )
        }
    }
}

extension ActivityContent<FlightActivityContent> {
    fileprivate init(_ flight: FlightActivityContent) {
        // Without updates from the app, the predictions are only good for some minutes. iOS draws the activity again at this
        // time. After the landing, it then shows the time of day instead of a countdown that has ended.
        let landing = flight.landing.map { $0.date + 1 } ?? .distantPast
        self.init(state: flight, staleDate: landing > .now ? landing : .now + SkyScene.validity)
    }
}
