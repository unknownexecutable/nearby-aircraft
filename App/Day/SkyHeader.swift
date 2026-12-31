import NearbyAircraftPresentation
import SwiftUI

/// Where the user has moved the sun. Only the views that show the sky change with it.
@MainActor @Observable
final class SunDial {
    /// `nil` for now.
    var shownDate: Date?
}

/// The sky above the user in the colors of this minute. It is behind everything on the page.
struct SkyBackdrop: View {
    let day: DayLight?
    let dial: SunDial

    var body: some View {
        let light = day?.light(at: dial.shownDate ?? .now)
        let ground = LineDrawing.Color.background.components
        LinearGradient(
            stops: [
                Gradient.Stop(color: Color(light?.zenith ?? ground), location: 0),
                Gradient.Stop(color: Color(light?.middle ?? ground), location: 0.24),
                // A little darker toward the horizon, so that all texts are easy to read.
                Gradient.Stop(color: Color((light?.horizon ?? ground) * 0.75), location: 0.42),
                Gradient.Stop(color: Color(ground), location: 0.68),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .overlay { Stars().opacity(light?.starOpacity ?? 0) }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// Not those that are really there. The sight shows where to look.
private struct Stars: View {
    var body: some View {
        Canvas { @Sendable context, size in
            // The same every time, and denser toward the zenith.
            for index in 1...90 {
                let (x, y) = (Double(index) * 0.618_034, Double(index) * 0.754_878)
                let height = pow(y - y.rounded(.down), 1.6)
                let position = CGPoint(x: (x - x.rounded(.down)) * size.width, y: height * size.height * 0.36)
                let radius = index.isMultiple(of: 7) ? 1.1 : 0.6
                let rect = CGRect(x: position.x - radius, y: position.y - radius, width: 2 * radius, height: 2 * radius)
                context.fill(
                    Path(ellipseIn: rect),
                    with: .color(.white.opacity((1 - height) * (radius > 1 ? 0.9 : 0.55)))
                )
            }
        }
    }
}

/// The light of the day, along which the user can move the sun, and the ring of the year.
struct SkyHeader: View {
    let day: DayLight
    let dial: SunDial

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(Date.now, format: .dateTime.weekday(.wide).month().day()).font(.title3.weight(.semibold))
                    if let date = dial.shownDate {
                        Text(date, format: .dateTime.hour().minute()).monospacedDigit()
                    } else if let sunset = day.sunset, sunset > .now {
                        Text("Sunset at \(sunset, format: .dateTime.hour().minute())")
                    } else if let sunrise = day.sunrise, sunrise > .now {
                        Text("Sunrise at \(sunrise, format: .dateTime.hour().minute())")
                    }
                }
                .contentTransition(.opacity)
                Spacer()
                YearRingView()
            }
            DayStrip(day: day, dial: dial)
        }
        .padding(.vertical, 8)
    }
}

private struct YearRingView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let collection = model.collection { ring(of: collection) }
    }

    private func ring(of collection: CollectionOverview) -> some View {
        LineDrawingCanvas(drawing: collection.year.drawing, size: YearRing.size)
            .frame(width: 132, height: 132)
            .overlay {
                VStack(spacing: 0) {
                    Text(collection.streak, format: .number)
                        .font(.system(.title, design: .rounded, weight: .semibold))
                        .contentTransition(.numericText(value: Double(collection.streak)))
                        .foregroundStyle(Color(.evening(0.06)))
                    Text("Streak").font(.caption2).foregroundStyle(.secondary)
                }
            }
            .animation(.smooth, value: collection.year.litDayCount)
            .accessibilityElement()
            .accessibilityLabel("Streak: \(collection.streak) days")
            .accessibilityValue("^[\(collection.year.litDayCount) day](inflect: true) with an aircraft this year")
    }
}

/// The colors of the sky from midnight to midnight.
private struct DayStrip: View {
    let day: DayLight
    let dial: SunDial
    @GestureState private var isHeld = false

    private static let height: CGFloat = 30
    private static let inset: CGFloat = 15

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let date = dial.shownDate ?? .now
            let isDay = day.sunElevation(at: date) > -0.833
            ZStack {
                LinearGradient(colors: day.colors.map { Color($0) }, startPoint: .leading, endPoint: .trailing)
                    .clipShape(.capsule)
                    .overlay { Capsule().strokeBorder(.white.opacity(0.16), lineWidth: 0.5) }
                Circle()
                    .fill(Color(isDay ? .evening(0.1) : .ink))
                    .frame(width: isDay ? 20 : 14)
                    .shadow(color: Color(isDay ? .evening(0) : .flash).opacity(0.9), radius: 10)
                    .position(x: Self.inset + (width - 2 * Self.inset) * day.part(of: date), y: Self.height / 2)
                    .animation(.snappy(duration: 0.25), value: isDay)
            }
            .contentShape(.rect)
            .gesture(
                // The list still scrolls when the finger moves up or down.
                DragGesture(minimumDistance: 10)
                    .updating($isHeld) { _, isHeld, _ in isHeld = true }
                    .onChanged { drag in
                        dial.shownDate = day.date(at: (drag.location.x - Self.inset) / max(1, width - 2 * Self.inset))
                    }
            )
            // The list can also take the finger over.
            .onChange(of: isHeld) {
                if !isHeld { withAnimation(.spring(duration: 0.8, bounce: 0.2)) { dial.shownDate = nil } }
            }
            // The sun rises and sets.
            .sensoryFeedback(.impact(weight: .light), trigger: isDay)
        }
        .frame(height: Self.height)
        .accessibilityHidden(true)
    }
}

extension Color {
    /// - Parameter components: Red, green and blue in sRGB.
    init(_ components: SIMD3<Double>) { self.init(red: components.x, green: components.y, blue: components.z) }
}
