import NearbyAircraftDemo
import NearbyAircraftPresentation
import SwiftUI
import WidgetKit

/// The widgets, the Live Activity and the card of Siri next to each other, about as large as on an iPhone 17.
struct WidgetGallery: View {
    let demo: Demo
    @State private var summary: AircraftSummary?

    private static let small = CGSize(width: 170, height: 170)
    private static let medium = CGSize(width: 364, height: 170)
    private static let large = CGSize(width: 364, height: 382)

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    HomeScreenView(entry: RadarProvider().sample(size: Self.small)).tile(Self.small)
                    HomeScreenView(entry: RadarProvider().sample(size: Self.medium)).tile(Self.medium)
                    HomeScreenView(entry: RadarProvider().sample(size: Self.large)).tile(Self.large)
                    HStack {
                        HomeScreenView(entry: entry(.noConnection)).tile(Self.small)
                        HomeScreenView(entry: entry(.noLocation)).tile(Self.small)
                    }
                    HStack(spacing: 24) {
                        lockScreen(.accessoryCircular, width: 72)
                        lockScreen(.accessoryRectangular, width: 160)
                    }
                    lockScreen(.accessoryInline, width: 234)
                    if let activity = demo.activity {
                        FlightActivityView(flight: activity, isStale: false)
                            .frame(width: 370)
                            .background(.quaternary, in: .rect(cornerRadius: 24))
                    }
                    if let summary {
                        AircraftSnippetView(summary: summary, units: demo.model.settings.units)
                            .background(.quaternary, in: .rect(cornerRadius: 24))
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .navigationTitle("Outside of the app")
        }
        .task { summary = await demo.model.nearbySummaries().first { $0.isInView } }
    }

    private func entry(_ contents: RadarEntry.Contents) -> RadarEntry {
        RadarEntry(date: .now, contents: contents, units: demo.model.settings.units)
    }

    private func lockScreen(_ family: WidgetFamily, width: Double) -> some View {
        LockScreenView(entry: RadarProvider().sample(size: .zero), family: family).frame(width: width, height: 72)
    }
}

extension View {
    /// A widget on the Home Screen has a margin and round corners.
    fileprivate func tile(_ size: CGSize) -> some View {
        padding().frame(width: size.width, height: size.height).background(.background, in: .rect(cornerRadius: 24))
    }
}
