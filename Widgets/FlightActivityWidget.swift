import ActivityKit
import NearbyAircraftPresentation
import SwiftUI
import WidgetKit

/// The followed flight on the Lock Screen and in the Dynamic Island.
struct FlightActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: FlightActivityAttributes.self) { context in
            FlightSummary(flight: context.state)
                .opacity(context.isStale ? 0.5 : 1)
                .padding()
                .widgetURL(DeepLink.aircraft(context.attributes.address).url)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.center) { FlightSummary(flight: context.state) }
            } compactLeading: {
                Text(context.state.name)
            } compactTrailing: {
                // A countdown takes all the width that it can get.
                if let landing = context.state.landing { CountdownText(date: landing.date).frame(maxWidth: 48) }
            } minimal: {
                Image(systemName: "airplane")
            }
            .widgetURL(DeepLink.aircraft(context.attributes.address).url)
        }
    }
}

private struct FlightSummary: View {
    let flight: FlightActivityContent

    var body: some View {
        VStack(alignment: .leading) {
            HStack {
                Text(verbatim: flight.name).font(.headline)
                Text(verbatim: flight.type)
                Spacer()
                if let landing = flight.landing {
                    Text(verbatim: landing.runway)
                    CountdownText(date: landing.date)
                }
            }
            Text(
                verbatim: AppSettings.stored.units.text(
                    status: flight.status,
                    altitude: flight.altitude,
                    speed: flight.groundSpeed
                )
            )
        }
    }
}
