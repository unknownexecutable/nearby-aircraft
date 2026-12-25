import AppIntents
import SwiftUI
import WidgetKit

enum Radius: String, AppEnum {
    case five = "5 nm", ten = "10 nm", twentyFive = "25 nm", fifty = "50 nm", hundred = "100 nm"
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Search radius"
    static let caseDisplayRepresentations: [Radius: DisplayRepresentation] = [.five: "5 nm", .ten: "10 nm", .twentyFive: "25 nm", .fifty: "50 nm", .hundred: "100 nm"]
}

struct RadarSettings: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Nearby Aircraft"
    static let description = IntentDescription("The aircraft around you, live.")
    @Parameter(title: "Search radius", default: .twentyFive) var radius: Radius
    @Parameter(title: "Ground traffic", default: false) var ground: Bool
}

struct RadarEntry: TimelineEntry {
    let date: Date
    var root: Piece?
    var choice = Choice()
    var canvas = CGSize(width: 342, height: 162)
    var scale: CGFloat = 1
}

struct RadarProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> RadarEntry { RadarEntry(date: Date()) }

    func snapshot(for settings: RadarSettings, in context: Context) async -> RadarEntry {
        await entries(settings, context, isGallery: context.isPreview).first ?? RadarEntry(date: Date())
    }

    func timeline(for settings: RadarSettings, in context: Context) async -> Timeline<RadarEntry> {
        let choice = Choice(radius: settings.radius.rawValue, ground: settings.ground)
        let trouble = await Engine.shared.refresh(choice, isTap: false)
        let all = await entries(settings, context, isGallery: false)
        // Sooner again after a miss. iOS decides when it really comes.
        return Timeline(entries: all.isEmpty ? [RadarEntry(date: Date())] : all, policy: .after(Date().addingTimeInterval(trouble == nil ? 300 : 120)))
    }

    private func entries(_ settings: RadarSettings, _ context: Context, isGallery: Bool) async -> [RadarEntry] {
        var family = "medium", nominal = CGSize(width: 342, height: 162)
        switch context.family {
        case .systemSmall: family = "small"; nominal = CGSize(width: 162, height: 162)
        case .systemLarge: family = "large"; nominal = CGSize(width: 342, height: 358)
        case .accessoryCircular: family = "circular"; nominal = context.displaySize
        case .accessoryRectangular: family = "rectangular"; nominal = context.displaySize
        case .accessoryInline: family = "inline"; nominal = context.displaySize
        default: break
        }
        // The widget is drawn at one size and scaled to this iPhone.
        let scale = max(0.1, min(context.displaySize.width / nominal.width, context.displaySize.height / nominal.height))
        let canvas = CGSize(width: context.displaySize.width / scale, height: context.displaySize.height / scale)
        let choice = Choice(radius: settings.radius.rawValue, ground: settings.ground)
        let sample = isGallery ? Sample.load() : nil
        let frames = await Engine.shared.frames(choice, family: family, size: canvas, sample: sample?.state, now: sample?.now ?? Date())
        return frames.map { RadarEntry(date: sample == nil ? $0.date : Date(), root: $0.root, choice: choice, canvas: canvas, scale: scale) }
    }
}

struct RadarView: View {
    let entry: RadarEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            if let root = entry.root {
                if family == .accessoryCircular || family == .accessoryRectangular || family == .accessoryInline {
                    PieceView(piece: root, choice: entry.choice)
                } else {
                    PieceView(piece: root, choice: entry.choice)
                        .frame(width: entry.canvas.width, height: entry.canvas.height, alignment: .topLeading)
                        .scaleEffect(entry.scale, anchor: .topLeading)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            } else {
                Color.clear
            }
        }
        .containerBackground(Color(css: "#050506"), for: .widget)
    }
}

struct RadarWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "NearbyAircraft", intent: RadarSettings.self, provider: RadarProvider()) { RadarView(entry: $0) }
            .configurationDisplayName("Nearby Aircraft")
            .description("The aircraft around you on a live radar map.")
            .supportedFamilies([.systemMedium, .systemSmall, .systemLarge, .accessoryRectangular, .accessoryCircular, .accessoryInline])
            .contentMarginsDisabled()
    }
}

@main
struct RadarBundle: WidgetBundle {
    var body: some Widget { RadarWidget() }
}
