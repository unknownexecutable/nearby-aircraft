import NearbyAircraftCore
import NearbyAircraftPresentation
import SwiftUI

/// When the Space Station passes, and its way across the sky.
struct SpaceStationScreen: View {
    @Environment(AppModel.self) private var model
    @State private var forecast: SpaceStationForecast?
    /// To which the user has moved the station.
    @State private var chosenDate: Date?

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            List {
                switch forecast {
                case .pass(let pass): contents(of: pass)
                case .notVisible:
                    ContentUnavailableView(
                        "No visible pass",
                        systemImage: "sparkle",
                        description: Text("For the next ten days, the Space Station cannot be seen from here.")
                    )
                case .unknown:
                    ContentUnavailableView(
                        "The next pass is unknown",
                        systemImage: "sparkle",
                        description: Text("The app needs your location and a connection for it.")
                    )
                case nil: ProgressView().frame(maxWidth: .infinity)
                }
                Section {
                    Toggle(
                        "Tell me before it comes",
                        systemImage: "bell",
                        isOn: $model.settings.announcesSpaceStation
                    )
                } footer: {
                    Text(
                        """
                        It looks like a very bright star that moves and does not blink. It shines because the sun still \
                        reaches it up there while it is dark down here.
                        """
                    )
                }
            }
            .navigationTitle("Space Station")
            .navigationBarTitleDisplayMode(.inline)
        }
        .foregroundTask { for await forecast in model.core.spaceStationForecasts() { self.forecast = forecast } }
    }

    @ViewBuilder
    private func contents(of pass: SpaceStationPass) -> some View {
        // During the pass, the station moves.
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            VStack(spacing: 14) {
                PassTitle(pass: pass, date: timeline.date, chosenDate: chosenDate)
                let drawing = SpaceStationDrawing(of: pass, at: chosenDate ?? timeline.date).drawing
                LineDrawingCanvas(drawing: drawing, size: SpaceStationDrawing.size)
                    // In landscape, it would be higher than the screen.
                    .frame(maxWidth: SpaceStationDrawing.size.width)
                    .overlay { finger(on: pass) }
                    .accessibilityHidden(true)
            }
        }
        .listRowBackground(Color(.background))
        .listRowSeparator(.hidden)
        Section {
            PassRow(title: pass.comesOutOfShadow ? "Comes out of the Earth's shadow" : "Appears", point: pass.start)
            if pass.peak != pass.start, pass.peak != pass.end { PassRow(title: "Highest", point: pass.peak) }
            PassRow(title: pass.entersShadow ? "Enters the Earth's shadow" : "Disappears", point: pass.end)
        }
    }

    /// The user can move the station along its way.
    private func finger(on pass: SpaceStationPass) -> some View {
        GeometryReader { geometry in
            let scale = SpaceStationDrawing.size.width / max(1, geometry.size.width)
            Color.clear
                .contentShape(.rect)
                .gesture(
                    PanGesture(directions: .all) { pan in
                        let point = CGPoint(x: pan.location.x * scale, y: pan.location.y * scale)
                        chosenDate = SpaceStationDrawing.date(on: pass, closestTo: point)
                    } onEnd: { _ in
                        chosenDate = nil
                    }
                )
        }
        .sensoryFeedback(.selection, trigger: chosenDate.map { Int($0.timeIntervalSince(pass.start.date) / 60) })
    }
}

/// How long it takes until the station appears, or where it is at the time that the user has chosen.
private struct PassTitle: View {
    let pass: SpaceStationPass
    let date: Date
    let chosenDate: Date?

    var body: some View {
        VStack(spacing: 2) {
            Group {
                if let chosenDate {
                    Text(chosenDate, format: .dateTime.hour().minute().second())
                } else if date > pass.end.date {
                    Text("It is gone")
                } else if date >= pass.start.date {
                    Text("Look up now").foregroundStyle(Color(.flash))
                } else if pass.start.date < date + 86_400 {
                    Text(timerInterval: date...pass.start.date, countsDown: true)
                } else {
                    // It can be more than a week until then.
                    Text(pass.start.date, format: .dateTime.weekday().month().day().hour().minute())
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .font(.system(.largeTitle, design: .rounded, weight: .semibold).monospacedDigit())
            .contentTransition(.numericText())
            Text(place(at: chosenDate ?? date)).font(.subheadline).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func place(at date: Date) -> LocalizedStringKey {
        let point = pass.point(closestTo: date)
        return "\(point.azimuth.directionName.localizedCapitalized), \(point.elevation.angleText) above the horizon"
    }
}

private struct PassRow: View {
    let title: LocalizedStringKey
    let point: SpaceStationPass.Point

    var body: some View {
        LabeledContent {
            Text(point.date, format: .dateTime.hour().minute()).monospacedDigit()
        } label: {
            Text(title)
            Text("\(point.azimuth.directionName.localizedCapitalized), \(point.elevation.angleText)")
        }
    }
}
