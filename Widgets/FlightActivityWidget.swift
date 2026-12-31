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
                .opacity(context.isStale ? 0.6 : 1)
                .activityBackgroundTint(Color(.background).opacity(0.6))
                .widgetURL(DeepLink.aircraft(context.attributes.address).url)
        } dynamicIsland: { context in
            let flight = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { FlightPicture(flight: flight).frame(width: 76) }
                DynamicIslandExpandedRegion(.trailing) { StopButton(flight: flight) }
                DynamicIslandExpandedRegion(.center) { FlightTitle(flight: flight) }
                DynamicIslandExpandedRegion(.bottom) { FlightEvents(flight: flight, isStale: context.isStale) }
            } compactLeading: {
                FlightSymbol(flight: flight)
            } compactTrailing: {
                // A countdown takes all the width that it can get.
                if let date = flight.nextDate(after: .now) {
                    CountdownText(date: date, isStale: context.isStale)
                        .foregroundStyle(Color(flight.appearance?.date == date ? .flash : .evening(0)))
                        .frame(maxWidth: 48)
                }
            } minimal: {
                FlightSymbol(flight: flight)
            }
            .keylineTint(Color(.phosphor))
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
        case .small:
            VStack(alignment: .leading) {
                HStack {
                    FlightSymbol(flight: flight)
                    Text(verbatim: flight.name).font(.headline)
                }
                FlightEvents(flight: flight, isStale: isStale)
            }
        default:
            HStack(spacing: 14) {
                FlightPicture(flight: flight).frame(width: 104)
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .top) {
                        FlightTitle(flight: flight)
                        Spacer(minLength: 0)
                        StopButton(flight: flight)
                    }
                    FlightEvents(flight: flight, isStale: isStale)
                }
            }
            .padding()
        }
    }
}

/// Where in the sky the aircraft comes into view, or the aircraft itself.
private struct FlightPicture: View {
    let flight: FlightActivityContent

    var body: some View {
        if let (drawing, size) = flight.picture {
            LineDrawingCanvas(drawing: drawing, size: size).accessibilityHidden(true)
        }
    }
}

private struct FlightSymbol: View {
    let flight: FlightActivityContent

    var body: some View {
        Group {
            if let symbol = flight.symbol {
                LineDrawingCanvas(drawing: symbol.drawing, size: AircraftSymbol.size)
            } else {
                Image(systemName: "airplane")
            }
        }
        .frame(width: 24, height: 24)
        .accessibilityLabel(Text(verbatim: flight.name))
    }
}

private struct FlightTitle: View {
    let flight: FlightActivityContent

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(verbatim: flight.name).font(.headline)
                Text(verbatim: flight.type.string).font(.subheadline).foregroundStyle(.secondary)
            }
            Text(
                verbatim: AppSettings.stored.units.text(
                    status: flight.status,
                    altitude: flight.altitude,
                    speed: flight.groundSpeed
                )
            )
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
        .lineLimit(1)
    }
}

/// When the flight comes into view, and when it lands.
private struct FlightEvents: View {
    let flight: FlightActivityContent
    let isStale: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if let appearance = flight.appearance {
                event(at: appearance.date, "In view, \(appearance.azimuth.compassText)", Color(.flash))
            }
            // Low is amber and high is blue, as everywhere in the app.
            if let landing = flight.landing { event(at: landing.date, "\(landing.runway)", Color(.evening(0))) }
        }
    }

    private func event(at date: Date, _ title: LocalizedStringKey, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            CountdownText(date: date, isStale: isStale)
                .font(.system(.title, design: .rounded, weight: .semibold))
                .foregroundStyle(color)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private struct StopButton: View {
    let flight: FlightActivityContent

    var body: some View {
        if !flight.status.isOver {
            Button(intent: StopFollowingIntent()) {
                Label("Stop following", systemImage: "xmark").labelStyle(.iconOnly).font(.footnote.weight(.bold))
            }
            .buttonBorderShape(.circle)
            .tint(.secondary)
        }
    }
}
