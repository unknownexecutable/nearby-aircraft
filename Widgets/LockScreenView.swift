import NearbyAircraftCore
import NearbyAircraftPresentation
import SwiftUI
import WidgetKit

/// The closest aircraft on the Lock Screen.
struct LockScreenView: View {
    let entry: RadarEntry
    let family: WidgetFamily

    var body: some View {
        Group {
            if family == .accessoryRectangular, case .picture(let picture) = entry.contents, !picture.isLive,
                let flight = picture.lastFlight
            {
                LastFlightView(flight: flight, date: entry.date - (picture.time - picture.scene.timestamp))
            } else if case .picture(let picture) = entry.contents, picture.isLive, let flight = picture.closestFlight {
                switch family {
                case .accessoryInline:
                    Label("\(flight.track.name) \(position(of: flight))", systemImage: "airplane")
                case .accessoryCircular: CompassDial(azimuth: flight.skyPosition.azimuth, text: distance(of: flight))
                default: ClosestFlightView(flight: flight, position: position(of: flight), units: entry.units)
                }
            } else {
                // There is no aircraft, or it is not known where it is.
                Image(systemName: "airplane").foregroundStyle(.secondary)
            }
        }
        .widgetURL(DeepLink.nearby.url)
    }

    private func distance(of flight: NearbyFlight) -> String { entry.units.text(distance: flight.distance) }

    private func position(of flight: NearbyFlight) -> String {
        "\(distance(of: flight)) \(flight.skyPosition.azimuth.compassText)"
    }
}

private struct ClosestFlightView: View {
    let flight: NearbyFlight
    let position: String
    let units: UnitSystem

    var body: some View {
        HStack(spacing: 6) {
            if let symbol = AircraftSymbol(of: flight.track.type, heading: flight.track.heading, in: .ink) {
                LineDrawingCanvas(drawing: symbol.drawing, size: AircraftSymbol.size)
                    .frame(width: 40)
                    .widgetAccentable()
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading) {
                Text(flight.track.typeName).font(.headline).widgetAccentable()
                Text(verbatim: flight.track.name)
                Text(verbatim: "\(position), \(units.text(altitude: flight.altitude))")
            }
            .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// What was there at the last refresh. iOS decides when the next one is.
private struct LastFlightView: View {
    let flight: NearbyFlight
    let date: Date

    var body: some View {
        VStack(alignment: .leading) {
            Text(flight.track.typeName).font(.headline)
            Text(verbatim: flight.track.name)
            Text("At \(date, format: .dateTime.hour().minute())")
        }
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A mark in the direction of the aircraft. North is at the top.
private struct CompassDial: View {
    let azimuth: Degrees
    let text: String

    var body: some View {
        ZStack {
            AccessoryWidgetBackground()
            Image(systemName: "location.north.fill")
                .font(.caption2)
                .frame(maxHeight: .infinity, alignment: .top)
                .rotationEffect(.degrees(azimuth))
                .widgetAccentable()
            Text(verbatim: text).font(.caption2).minimumScaleFactor(0.5).padding(8)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(text), \(azimuth.directionName)")
    }
}
