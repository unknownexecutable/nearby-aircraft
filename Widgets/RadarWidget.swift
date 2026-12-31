import AppIntents
import NearbyAircraftCore
import NearbyAircraftPresentation
import SwiftUI
import WidgetKit

/// The aircraft around the user on the Home Screen, in StandBy and in CarPlay, and the closest one on the Lock Screen.
struct RadarWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "radar", intent: RadarConfiguration.self, provider: RadarProvider()) { entry in
            RadarView(entry: entry)
                .containerBackground(Color(.background), for: .widget)
                // Like the app, it is dark, no matter what the user has chosen for the Home Screen.
                .environment(\.colorScheme, .dark)
        }
        .configurationDisplayName("Radar")
        .description("The aircraft around you.")
        .supportedFamilies([
            .systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular, .accessoryInline,
        ])
    }
}

struct RadarConfiguration: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Radar"

    @Parameter(title: "Radius in nautical miles", default: 10, inclusiveRange: (3, 100))
    var radius: Int
}

struct RadarEntry: TimelineEntry {
    enum Contents: Sendable {
        case picture(RadarPicture)
        case noConnection
        case noLocation
    }

    let date: Date
    let contents: Contents
    let units: UnitSystem

    /// iOS brings the widget to the top of a stack when this is high.
    var relevance: TimelineEntryRelevance? {
        guard case .picture(let picture) = contents, picture.isLive else { return TimelineEntryRelevance(score: 0) }
        return TimelineEntryRelevance(score: Float(picture.scene.widgetRelevance))
    }
}

/// The aircraft and the map at a point in time.
struct RadarPicture: Sendable {
    let scene: SkyScene
    let background: MapPaths
    let baseMap: MapPaths?
    let time: Timestamp

    /// Whether the predictions are still good enough.
    var isLive: Bool { time - scene.timestamp < SkyScene.validity }

    var closestFlight: NearbyFlight? { closestFlight(at: time) }
    /// The one that was the closest when the traffic was loaded.
    var lastFlight: NearbyFlight? { closestFlight(at: scene.timestamp) }

    private func closestFlight(at time: Timestamp) -> NearbyFlight? {
        scene.closestAircraft(at: time).flatMap { scene.nearbyFlight($0, at: time) }
    }

    func draw(highlighted: AircraftAddress?, in context: GraphicsContext, _ size: CGSize) {
        let viewport = MapViewport(around: scene.area.center, radius: scene.area.radius, size: size)
        background.draw(in: context, viewport, with: baseMap)
        MapFrame(of: scene, in: viewport, at: time)
            .draw(in: context, highlighted: Set([highlighted].compactMap(\.self)))
    }
}

struct RadarProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> RadarEntry { sample(size: context.displaySize) }

    func snapshot(for configuration: RadarConfiguration, in context: Context) async -> RadarEntry {
        // The gallery does not wait for the servers.
        guard !context.isPreview else { return sample(size: context.displaySize) }
        return await timeline(for: configuration, in: context).entries.first ?? sample(size: context.displaySize)
    }

    func timeline(for configuration: RadarConfiguration, in context: Context) async -> Timeline<RadarEntry> {
        var settings = AppSettings.stored
        settings.core.radius = configuration.radius
        let core = AircraftCore.make(with: settings)
        let timeline = await WidgetTimeline.load(with: core, isLocationDenied: UserLocation.isDenied) {
            await UserLocation.current(timeout: 5)
        }
        let contents = contents(of: timeline, core.environment.clock, size: context.displaySize)
        return Timeline(
            entries: timeline.dates.map { RadarEntry(date: $0, contents: contents($0), units: settings.units) },
            policy: .after(timeline.refreshDate)
        )
    }

    /// Returns what the widget shows at a date.
    private func contents(
        of timeline: WidgetTimeline,
        _ clock: CoreClock,
        size: CGSize
    ) -> (Date) -> RadarEntry.Contents {
        switch timeline.contents {
        case .noConnection: return { _ in .noConnection }
        case .noLocation: return { _ in .noLocation }
        case .scene(let scene, let baseMap):
            let background = background(of: scene, size: size)
            let baseMap = baseMap.map { MapPaths($0) }
            return { date in
                let time = clock.timestamp(of: date)
                return .picture(RadarPicture(scene: scene, background: background, baseMap: baseMap, time: time))
            }
        }
    }

    private func background(of scene: SkyScene, size: CGSize) -> MapPaths {
        MapPaths(MapBackground(for: MapViewport(around: scene.area.center, radius: scene.area.radius, size: size)))
    }

    func sample(size: CGSize) -> RadarEntry {
        let scene = SkyScene.sample(at: .zero)
        let background = background(of: scene, size: size)
        let picture = RadarPicture(scene: scene, background: background, baseMap: nil, time: .zero)
        return RadarEntry(date: .now, contents: .picture(picture), units: AppSettings.stored.units)
    }
}

private struct RadarView: View {
    let entry: RadarEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .accessoryCircular, .accessoryRectangular, .accessoryInline: LockScreenView(entry: entry, family: family)
        default: HomeScreenView(entry: entry)
        }
    }
}

struct HomeScreenView: View {
    let entry: RadarEntry

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            switch entry.contents {
            case .picture(let picture): RadarPictureView(picture: picture)
            case .noConnection: Text("No connection")
            case .noLocation: Text("Allow the location in the Settings app to see the aircraft around you.")
            }
            Button(intent: RefreshIntent()) { Label("Refresh", systemImage: "arrow.clockwise") }
                .labelStyle(.iconOnly)
                .tint(Color(.ink))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        }
        .widgetURL(DeepLink.nearby.url)
    }
}

private struct RadarPictureView: View {
    let picture: RadarPicture

    var body: some View {
        let closest = picture.closestFlight
        Canvas { @Sendable [picture] context, size in picture.draw(highlighted: closest?.id, in: context, size) }
            .font(.system(size: MapFrame.symbolSize))
            .opacity(picture.isLive ? 1 : 0.5)
        if let closest {
            // On a tinted or clear Home Screen, only this has the color of the user.
            Text(verbatim: closest.track.name).font(.headline).foregroundStyle(Color(.highlight)).widgetAccentable()
        }
    }
}
