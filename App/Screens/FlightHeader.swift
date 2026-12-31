import NearbyAircraftCore
import NearbyAircraftPresentation
import SwiftUI

/// What an aircraft is, where it comes from and goes to, and where it is at the moment.
struct FlightHeader: View {
    let track: Track
    let details: FlightDetails
    /// `nil` if it is not close to the user.
    let flight: NearbyFlight?
    /// When the user has seen this very aircraft before.
    let lastMeeting: Date?
    @Environment(AppModel.self) private var model

    var body: some View {
        let units = model.settings.units
        VStack(spacing: 18) {
            HStack(spacing: 16) {
                if let type = Atlas.bundled.aircraftType(track.type) {
                    let isClosest = model.closestAircraft == track.address
                    let portrait = AircraftPortrait(of: type, at: track.altitude, isClosest: isClosest)
                    LineDrawingCanvas(drawing: portrait.drawing, size: AircraftPortrait.size)
                        .frame(width: 96, height: 96)
                        .shadow(color: Color(portrait.color).opacity(0.55), radius: 12)
                        .rotationEffect(.degrees(24))
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(track.typeName).font(.title2.weight(.semibold)).lineLimit(2).minimumScaleFactor(0.8)
                    if let airline = details.airline { Text(verbatim: airline.name) }
                    if !track.registration.isEmpty {
                        Text(verbatim: track.registration.string).foregroundStyle(.secondary)
                    }
                    if let lastMeeting {
                        Text("You have met before, on \(lastMeeting, format: .dateTime.month().day())")
                            .foregroundStyle(Color(.flash))
                    }
                }
                .font(.subheadline)
                Spacer(minLength: 0)
            }
            if case .found(_, let leg) = details.route { RouteView(leg: leg, altitude: track.altitude) }
            HStack {
                let altitude = flight?.altitude ?? track.altitude
                Reading("Altitude", units.text(altitude: altitude), Color(.height(altitude)))
                Reading("Speed", units.text(speed: track.groundSpeed))
                if let flight { Reading("Distance", units.text(distance: flight.distance)) }
            }
        }
        .padding(.vertical, 4)
    }
}

/// A number that rolls to its next value.
private struct Reading: View {
    private let title: LocalizedStringKey
    private let value: String
    private let color: Color

    init(_ title: LocalizedStringKey, _ value: String, _ color: Color = .primary) {
        (self.title, self.value, self.color) = (title, value, color)
    }

    var body: some View {
        VStack(spacing: 2) {
            Text(verbatim: value)
                .font(.system(.headline, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .contentTransition(.numericText())
                .animation(.snappy, value: value)
                .foregroundStyle(color)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// The flight as an arc that is amber on the ground and blue at the top.
private struct RouteView: View {
    let leg: FlightRoute.Leg
    let altitude: Altitude

    private static let margin = 10.0
    @Environment(AppModel.self) private var model

    /// How far it still is, and when it is over.
    private var remainder: LocalizedStringResource {
        let distance = model.settings.units.text(distance: leg.remainingDistance)
        guard let time = leg.arrivalTime else { return "\(distance) to go" }
        let arrival = model.clock.date(of: time).formatted(date: .omitted, time: .shortened)
        return "\(distance) to go, lands at about \(arrival) your time"
    }

    var body: some View {
        VStack(spacing: 4) {
            GeometryReader { geometry in
                let arc = RouteArc(in: geometry.size, margin: Self.margin)
                let (position, angle) = arc.placement(at: leg.progress)
                ArcShape(arc: arc)
                    .stroke(.quaternary, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [1, 5]))
                ArcShape(arc: arc)
                    .stroke(
                        LinearGradient(
                            colors: [Color(.evening(1)), Color(.evening(0.5)), Color(.evening(0))],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        style: StrokeStyle(lineWidth: 2.5, lineCap: .round)
                    )
                    // What is behind the aircraft. Both have the same height, so the colors stay the same.
                    .mask(alignment: .leading) { Rectangle().frame(width: position.x) }
                Image(systemName: "airplane")
                    .font(.body)
                    .rotationEffect(.degrees(angle))
                    .position(position)
            }
            .frame(height: 68)
            HStack {
                Text(verbatim: leg.origin.code.string).font(.headline)
                Text(verbatim: leg.origin.city).foregroundStyle(.secondary)
                Spacer()
                Text(verbatim: leg.destination.city).foregroundStyle(.secondary)
                Text(verbatim: leg.destination.code.string).font(.headline)
            }
            .font(.subheadline)
            .lineLimit(1)
            Text(remainder).font(.footnote).foregroundStyle(.secondary).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(Text(leg.progress, format: .percent.precision(.fractionLength(0))))
    }
}

private struct ArcShape: Shape {
    let arc: RouteArc

    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: arc.start)
            path.addQuadCurve(to: arc.end, control: arc.control)
        }
    }
}
