import NearbyAircraftCore
import NearbyAircraftPresentation
import SwiftUI

/// Leads the user from the first turn of the beam to their first aircraft.
struct IntroductionPanel: View {
    let step: AppModel.Introduction
    @Environment(AppModel.self) private var model

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.2)) { timeline in
            let time = model.clock.timestamp(of: timeline.date)
            VStack(spacing: 18) {
                switch step {
                case .firstTurn:
                    FirstTurn(count: model.foundAircraftCount(at: time), isSkyEmpty: model.isSkyEmpty(at: time))
                case .firstAircraft: FirstAircraft(time: time)
                case .firstDay: FirstDay()
                case .nextAircraft: NextAircraft()
                }
            }
            .frame(maxWidth: .infinity)
        }
        .padding(22)
        .glassEffect(.regular, in: .rect(cornerRadius: 34))
        .frame(maxWidth: 440)
        .buttonBorderShape(.capsule)
        .controlSize(.large)
    }
}

private struct FirstTurn: View {
    let count: Int?
    let isSkyEmpty: Bool
    @Environment(AppModel.self) private var model
    @State private var isTakingLong = false

    var body: some View {
        if isSkyEmpty {
            VStack(spacing: 4) {
                Text("It is quiet up there").font(.title2.weight(.semibold))
                Text("The next aircraft appears by itself.").font(.subheadline).foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
        } else if let count {
            VStack(spacing: 2) {
                Text(count, format: .number)
                    .font(.system(.largeTitle, design: .rounded, weight: .semibold))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(count)))
                    .foregroundStyle(Color(.flash))
                Text("aircraft around you right now").font(.headline)
            }
            .animation(.snappy, value: count)
            .accessibilityElement(children: .combine)
            // Every aircraft that the beam meets can be felt.
            .haptic(.echo, trigger: count == 0 ? nil : count)
        } else {
            VStack(spacing: 14) {
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Looking around you").font(.headline)
                }
                if isTakingLong {
                    Text(
                        "This takes longer than usual. The radar goes on looking, and you can also choose a place in the settings of this app."
                    )
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    Button("Continue") { withAnimation(.smooth) { model.continueIntroduction() } }
                        .buttonStyle(.bordered)
                }
            }
            .animation(.smooth, value: isTakingLong)
            // Without a location, for example in a cellar, this step would never end.
            .task { isTakingLong = (try? await Task.sleep(for: .seconds(15))) != nil }
        }
    }
}

private struct FirstAircraft: View {
    let time: Timestamp
    @Environment(AppModel.self) private var model

    var body: some View {
        if let address = model.introducedAircraft, let flight = model.ownScene?.nearbyFlight(address, at: time) {
            let units = model.settings.units
            VStack(spacing: 4) {
                Text(address == model.closestAircraft ? "This one is closest" : "This one is easy to see")
                    .font(.subheadline)
                    .foregroundStyle(address == model.closestAircraft ? Color(.highlight) : Color(.flash))
                Text(flight.track.typeName).font(.title2.weight(.semibold)).multilineTextAlignment(.center)
                Text(
                    """
                    \(flight.track.name), \(units.text(distance: flight.distance)) \
                    \(flight.skyPosition.azimuth.compassText), \(flight.skyPosition.elevation.angleText) high
                    """
                )
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            }
            .accessibilityElement(children: .combine)
            Button {
                model.openSight(for: address)
            } label: {
                Label {
                    Text.onInk("Find it in the sky")
                } icon: {
                    Image(systemName: "viewfinder")
                }
                .foregroundStyle(Color(.background))
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            Button("Later") { withAnimation(.smooth) { model.continueIntroduction() } }.buttonStyle(.borderless)
        }
    }
}

/// The ring of the year after the first aircraft.
private struct FirstDay: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @State private var hasAppeared = false

    var body: some View {
        if let year = model.collection?.year {
            LineDrawingCanvas(drawing: year.drawing, size: YearRing.size)
                .frame(width: 190, height: 190)
                .overlay {
                    Text("Day 1").font(.system(.title2, design: .rounded, weight: .semibold))
                        .foregroundStyle(Color(.evening(0.06)))
                }
                .scaleEffect(hasAppeared || reducesMotion ? 1 : 0.8)
                .rotationEffect(.degrees(hasAppeared || reducesMotion ? 0 : -40))
                .accessibilityHidden(true)
                .onAppear {
                    withAnimation(.spring(duration: 0.9, bounce: 0.25)) { hasAppeared = true }
                    Haptics.play(.mark)
                }
        }
        Text("Every day you spot one lights its mark").font(.headline).multilineTextAlignment(.center)
        Button {
            withAnimation(.smooth) { model.continueIntroduction() }
        } label: {
            Text.onInk("Continue").frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
    }
}

/// The first reason for a notification.
private struct NextAircraft: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let view = model.nextNewType {
            VStack(spacing: 4) {
                Text("On its way to you").font(.subheadline).foregroundStyle(Color(.evening(0.1)))
                Text(view.track.typeName).font(.title2.weight(.semibold)).multilineTextAlignment(.center)
                Text("\(view.timeText(model.clock)), \(view.position.azimuth.compassText)")
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            Button {
                Task { await model.remind(of: view.id) }
            } label: {
                Label {
                    Text.onInk("Tell me before it comes")
                } icon: {
                    Image(systemName: "bell")
                }
                .foregroundStyle(Color(.background))
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            Button("Not now") { withAnimation(.smooth) { model.continueIntroduction() } }.buttonStyle(.borderless)
        }
    }
}
