import NearbyAircraftCore
import NearbyAircraftPresentation
import SwiftUI

/// What the user has gained by seeing an aircraft.
struct SightingScreen: View {
    let sighting: Sighting
    let senders: [String]
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    /// The card comes in first, then the stamp comes down, and then the user reads what they have gained, line by line.
    @State private var isCardShown = false
    @State private var isStamped = false
    @State private var shownGainCount = 0
    @State private var shownPoints = 0
    @State private var isComplete = false
    @State private var picture: Image?

    private var entry: CollectionOverview.Entry? { sighting.type.flatMap(model.collectionEntry) }

    var body: some View {
        VStack(spacing: 22) {
            if let entry {
                TiltingCard(card: CardView(entry, units: model.settings.units, isStamped: isStamped))
                    .overlay { if !reducesMotion { StampLight(isStamped: isStamped) } }
                    // The stamp presses the card down for a moment.
                    .keyframeAnimator(initialValue: 1.0, trigger: isStamped) { content, scale in
                        content.scaleEffect(scale)
                    } keyframes: { _ in
                        CubicKeyframe(1, duration: 0.14)
                        CubicKeyframe(0.965, duration: 0.05)
                        SpringKeyframe(1, duration: 0.5, spring: .bouncy)
                    }
                    .offset(y: isCardShown ? 0 : 420)
                    .rotationEffect(.degrees(isCardShown ? 0 : 14))
            } else {
                ContentUnavailableView("The type of this aircraft is not known", systemImage: "questionmark")
            }
            gains
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaInset(edge: .bottom) { buttons }
        .background(Color(.background))
        .haptic(.echo, trigger: shownGainCount == 0 ? nil : shownGainCount)
        .task { await present() }
    }

    private var gains: some View {
        VStack(spacing: 10) {
            let gains = model.gains(of: sighting, senders: senders)
            ForEach(gains.indices, id: \.self) { index in
                let isShown = index < shownGainCount
                GainLabel(gain: gains[index]).opacity(isShown ? 1 : 0).offset(y: isShown ? 0 : 12)
            }
            if model.points(for: sighting, senders: senders) > 0 {
                Text("+^[\(shownPoints) point](inflect: true)")
                    .font(.system(.title, design: .rounded, weight: .semibold))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(shownPoints)))
                    .foregroundStyle(Color(.evening(0.06)))
                    .opacity(shownPoints > 0 ? 1 : 0)
                    .scaleEffect(shownPoints > 0 ? 1 : 0.7)
            }
        }
    }

    private var buttons: some View {
        HStack(spacing: 12) {
            if let picture, let entry {
                ShareLink(item: picture, preview: SharePreview(entry.type.name, image: picture)) {
                    Label("Share the card", systemImage: "square.and.arrow.up").labelStyle(.iconOnly)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .transition(.scale.combined(with: .opacity))
            }
            Button {
                dismiss()
            } label: {
                Text.onInk("Continue").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
        }
        .controlSize(.large)
        .padding(.horizontal, 24)
        .padding(.bottom, 8)
        .opacity(isComplete ? 1 : 0)
        .disabled(!isComplete)
    }

    private func present() async {
        guard !isStamped else { return }
        withAnimation(reducesMotion ? nil : .spring(duration: 0.6, bounce: 0.22)) { isCardShown = true }
        guard await wait(0.6) else { return }
        withAnimation(reducesMotion ? nil : .easeIn(duration: 0.16)) { isStamped = true }
        guard await wait(0.15) else { return }
        Haptics.play(.stamp)
        model.play(.stamp)
        guard await wait(0.35) else { return }
        for index in model.gains(of: sighting, senders: senders).indices {
            withAnimation(.smooth(duration: 0.35)) { shownGainCount = index + 1 }
            guard await wait(0.16) else { return }
        }
        withAnimation(.spring(duration: 0.5, bounce: 0.35)) {
            shownPoints = model.points(for: sighting, senders: senders)
        }
        guard await wait(0.3) else { return }
        withAnimation(.smooth) { isComplete = true }
        guard await wait(0.4), let entry else { return }
        let card = CardView(entry, units: model.settings.units, isShared: true).picture
        withAnimation(.snappy) { picture = Image(uiImage: card) }
    }

    /// Returns `false` if the user has closed the page in the meantime.
    private func wait(_ duration: Double) async -> Bool {
        (try? await Task.sleep(for: .seconds(duration))) != nil
    }
}

private struct GainLabel: View {
    let gain: SightingGain
    @Environment(AppModel.self) private var model

    var body: some View {
        switch gain {
        case .newType: Label("The first one that you have seen", systemImage: "sparkle").font(.headline)
        case .meeting(let date):
            Label {
                Text("You have met this very aircraft before, on \(date, format: .dateTime.month().day())")
            } icon: {
                Image(systemName: "repeat")
            }
            .font(.headline)
            .foregroundStyle(Color(.flash))
        case .target(let target):
            Label("Goal reached: \(target.name(model.settings.units))", systemImage: "checkmark")
        case .tip(let friend): Label("\(friend) told you about it", systemImage: "person.2")
        case .streak(let count):
            Label("Streak: \(count) days", systemImage: "flame").foregroundStyle(Color(.evening(0.06)))
        }
    }
}

/// A ring of light that runs outward from the stamp when it hits the card.
private struct StampLight: View {
    let isStamped: Bool

    var body: some View {
        GeometryReader { geometry in
            Circle()
                .stroke(Color(.flash), lineWidth: 2)
                .frame(width: 84, height: 84)
                .keyframeAnimator(initialValue: 0.0, trigger: isStamped) { content, progress in
                    content.scaleEffect(1 + 2.4 * progress).opacity(progress > 0 ? 0.9 * (1 - progress) : 0)
                } keyframes: { _ in
                    LinearKeyframe(0, duration: 0.15)
                    CubicKeyframe(1, duration: 0.6)
                }
                .position(
                    x: CardFace.stampPosition.x * geometry.size.width,
                    y: CardFace.stampPosition.y * geometry.size.height
                )
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Adds an aircraft that the user sees to the collection.
struct SightingButton: View {
    let address: AircraftAddress
    /// Whether it is what the user most likely wants to do.
    var isProminent = false
    @Environment(AppModel.self) private var model

    var body: some View {
        let label = Label("I see it", systemImage: "eye")
        if isProminent {
            // The style has its own color for the text.
            Button(action: add) { label.foregroundStyle(Color(.background)) }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
        } else {
            Button(action: add) { label }.buttonStyle(.bordered)
        }
    }

    private func add() { Task { await model.addSighting(of: address) } }
}
