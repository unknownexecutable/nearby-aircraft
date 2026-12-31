import ActivityKit
import AppIntents
import NearbyAircraftCore
import NearbyAircraftPresentation
import SwiftUI
import WidgetKit

/// The followed flight on the Lock Screen and in the Dynamic Island, on an Apple Watch and in CarPlay.
struct FlightActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: FlightActivityAttributes.self) { context in
            FlightActivityView(flight: context.state, isStale: context.isStale)
                .opacity(context.isStale ? 0.5 : 1)
                .widgetURL(DeepLink.aircraft(context.attributes.address).url)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.center) {
                    FlightSummary(flight: context.state, isStale: context.isStale)
                }
                DynamicIslandExpandedRegion(.bottom) { StopButton(flight: context.state) }
            } compactLeading: {
                Text(context.state.name)
            } compactTrailing: {
                // A countdown takes all the width that it can get.
                if let date = context.state.nextDate(after: .now) {
                    CountdownText(date: date, isStale: context.isStale).frame(maxWidth: 48)
                }
            } minimal: {
                Image(systemName: "airplane")
            }
            .widgetURL(DeepLink.aircraft(context.attributes.address).url)
        }
        // The one for the watch and the car.
        .supplementalActivityFamilies([.small])
    }
}

struct FlightActivityView: View {
    let flight: FlightActivityContent
    let isStale: Bool
    @Environment(\.activityFamily) private var family

    var body: some View {
        switch family {
        case .small: FlightSummary(flight: flight, isStale: isStale)
        default:
            VStack(alignment: .leading) {
                FlightSummary(flight: flight, isStale: isStale)
                StopButton(flight: flight)
            }
            .padding()
        }
    }
}

private struct FlightSummary: View {
    let flight: FlightActivityContent
    let isStale: Bool

    var body: some View {
        VStack(alignment: .leading) {
            HStack {
                Text(verbatim: flight.name).font(.headline)
                Text(verbatim: flight.type)
                Spacer()
                if let landing = flight.landing {
                    Text(verbatim: landing.runway)
                    CountdownText(date: landing.date, isStale: isStale)
                }
            }
            Text(
                verbatim: AppSettings.stored.units.text(
                    status: flight.status,
                    altitude: flight.altitude,
                    speed: flight.groundSpeed
                )
            )
            if let appearance = flight.appearance {
                HStack {
                    Label("In view, \(appearance.azimuth.compassText)", systemImage: "eye")
                    Spacer()
                    CountdownText(date: appearance.date, isStale: isStale)
                }
            }
        }
    }
}

private struct StopButton: View {
    let flight: FlightActivityContent

    var body: some View {
        if !flight.status.isOver { Button(intent: StopFollowingIntent()) { Text("Stop following") } }
    }
}
