import Foundation
import NearbyAircraftCore

/// What a widget shows, when it needs a new picture, and when it should load new traffic.
///
/// All pictures come from the same scene, whose trajectories tell where the aircraft will be.
public struct WidgetTimeline: Sendable {
    public enum Contents: Sendable {
        case scene(SkyScene, BaseMap?)
        case noConnection
        /// The user does not allow the location, or it has never been known.
        case noLocation
    }

    public let contents: Contents
    /// At the last one, the predictions are too old to be shown as live.
    public let dates: [Date]
    public let refreshDate: Date

    /// iOS grants a widget about 40 to 70 refreshes per day.
    private static let refreshInterval: Seconds = 900
    private static let retryInterval: Seconds = 300

    private init(for scene: SkyScene, _ baseMap: BaseMap?, at now: Date, _ clock: CoreClock) {
        contents = .scene(scene, baseMap)
        let end = clock.date(of: scene.timestamp + SkyScene.validity)
        // The user most likely looks at the widget right after the refresh. Every picture needs memory in the extension.
        let steps: [Seconds] =
            Array(stride(from: 0, to: 60, by: 5)) + Array(stride(from: 60, to: SkyScene.validity, by: 20))
        dates = steps.map { now + $0 }.filter { $0 < end } + [end]
        refreshDate = now + Self.refreshInterval
    }

    private init(without reason: Contents, at now: Date, retryAfter interval: Seconds) {
        contents = reason
        dates = [now]
        refreshDate = now + interval
    }

    /// Loads the traffic around the user.
    ///
    /// - Parameters:
    ///   - isLocationDenied: Whether the user does not allow the app to use the location.
    ///   - currentLocation: Returns ``UserLocation/unknown`` if the widget cannot determine it in time.
    public static func load(
        with core: AircraftCore,
        isLocationDenied: Bool,
        currentLocation: @Sendable () async -> UserLocation
    ) async -> WidgetTimeline {
        let clock = core.environment.clock
        if isLocationDenied {
            core.setLocation(.denied)
        } else if core.observedLocation == nil {
            let location = await currentLocation()
            // The device asks separately whether widgets may use the location. If they may not, there still is the last one of
            // the app.
            core.setLocation(location == .denied ? .unknown : location)
        }
        do {
            let scene = try await core.refresh(for: .widget, timeout: 18)
            return WidgetTimeline(for: scene, core.baseMap.value, at: clock.date, clock)
        } catch is LocationError {
            // The app also reloads the widget when the user leaves it.
            return WidgetTimeline(without: .noLocation, at: clock.date, retryAfter: 6 * 3600)
        } catch {
            return WidgetTimeline(without: .noConnection, at: clock.date, retryAfter: retryInterval)
        }
    }
}

extension SkyScene {
    /// How much the widget is worth being on top of a stack, compared with other times.
    public var widgetRelevance: Double { flights.contains { $0.track.rarity() != nil } ? 10 : 1 }
}
