import AppIntents
import NearbyAircraftCore
import NearbyAircraftPresentation
import SwiftUI
import WidgetKit

/// The aircraft around the user on the Home Screen.
struct RadarWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "radar", intent: RadarConfiguration.self, provider: RadarProvider()) { entry in
            RadarView(entry: entry).containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Radar")
        .description("The aircraft around you.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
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
}

/// The aircraft and the map at a point in time.
struct RadarPicture: Sendable {
    let scene: SkyScene
    let background: MapPaths
    let baseMap: MapPaths?
    let time: Timestamp

    /// Whether the predictions are still good enough.
    var isLive: Bool { time - scene.timestamp < SkyScene.validity }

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
        return Timeline(
            entries: entries(of: timeline, core.environment.clock, size: context.displaySize),
            policy: .after(timeline.refreshDate)
        )
    }

    private func entries(of timeline: WidgetTimeline, _ clock: CoreClock, size: CGSize) -> [RadarEntry] {
        switch timeline.contents {
        case .noConnection: return timeline.dates.map { RadarEntry(date: $0, contents: .noConnection) }
        case .noLocation: return timeline.dates.map { RadarEntry(date: $0, contents: .noLocation) }
        case .scene(let scene, let baseMap):
            let background = background(of: scene, size: size)
            let baseMap = baseMap.map { MapPaths($0) }
            return timeline.dates.map { date in
                let time = clock.timestamp(of: date)
                let picture = RadarPicture(scene: scene, background: background, baseMap: baseMap, time: time)
                return RadarEntry(date: date, contents: .picture(picture))
            }
        }
    }

    private func background(of scene: SkyScene, size: CGSize) -> MapPaths {
        MapPaths(MapBackground(for: MapViewport(around: scene.area.center, radius: scene.area.radius, size: size)))
    }

    private func sample(size: CGSize) -> RadarEntry {
        let scene = SkyScene.sample(at: .zero)
        let background = background(of: scene, size: size)
        let picture = RadarPicture(scene: scene, background: background, baseMap: nil, time: .zero)
        return RadarEntry(date: .now, contents: .picture(picture))
    }
}

private struct RadarView: View {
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
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        }
        .widgetURL(DeepLink.nearby.url)
    }
}

private struct RadarPictureView: View {
    let picture: RadarPicture

    var body: some View {
        let closest = picture.scene.closestAircraft(at: picture.time)
        Canvas { @Sendable [picture] context, size in picture.draw(highlighted: closest, in: context, size) }
            .font(.system(size: MapFrame.symbolSize))
            .opacity(picture.isLive ? 1 : 0.5)
        if let track = closest.flatMap({ picture.scene[$0]?.track }) {
            Text(verbatim: track.name).font(.headline).foregroundStyle(.tint)
        }
    }
}
