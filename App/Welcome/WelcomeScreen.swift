import NearbyAircraftPresentation
import SwiftUI

/// The dark tube after the first launch. The user holds the switch until the tube is warm, and that turns the radar on.
struct WelcomeScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var tube = TubeWarmth()
    @State private var titleProgress = 0.0
    @GestureState private var isHeld = false

    private static let title = ["What's up", "there?"].map { Lettering($0, height: 34, lineWidth: 2.4) }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60)) { timeline in
            let warmth = tube.warmth(at: timeline.date)
            // In landscape, one column would be higher than the screen.
            let layout =
                verticalSizeClass == .compact
                ? AnyLayout(HStackLayout(spacing: 40)) : AnyLayout(VStackLayout(spacing: 16))
            layout {
                VStack(spacing: 16) {
                    ForEach(Self.title.indices, id: \.self) { index in
                        LetteringView(lettering: Self.title[index], progress: titleProgress)
                    }
                }
                .accessibilityHidden(true)
                Spacer()
                VStack(spacing: 16) {
                    PowerSwitch(warmth: warmth)
                        .gesture(DragGesture(minimumDistance: 0).updating($isHeld) { _, isHeld, _ in isHeld = true })
                        .accessibilityElement()
                        .accessibilityLabel("Turn the radar on")
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { turnOn() }
                        .padding(.bottom, 12)
                    Text(tube.isHeated ? "Keep holding" : "Hold to find out")
                        .font(.headline)
                        .contentTransition(.opacity)
                        .animation(.smooth(duration: 0.25), value: tube.isHeated)
                    Text(
                        "It needs your location, which is rounded to about half a mile before it is sent to the aircraft databases."
                    )
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 300)
                }
            }
            .padding(.top, verticalSizeClass == .compact ? 24 : 64)
            .padding(.bottom, 24)
            .padding(.horizontal, 24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { TubeLight(center: model.scope.center, warmth: warmth) }
        }
        .foregroundStyle(Color(.ink))
        .accessibilityAddTraits(.isModal)
        .onAppear {
            withAnimation(reducesMotion ? nil : .easeInOut(duration: 1.8).delay(0.4)) { titleProgress = 1 }
        }
        .onChange(of: isHeld) {
            // While the radar opens, the page is still there, and the finger leaves the switch.
            guard !model.hasFinishedWelcome else { return }
            tube.setHeated(isHeld, at: .now)
            if isHeld { Haptics.play(.warmUp(from: tube.warmth(at: .now))) } else { Haptics.stop() }
        }
        .task(id: isHeld) {
            guard isHeld else { return }
            // Ends early when the user lets go.
            guard (try? await Task.sleep(for: .seconds(tube.remainingDuration(at: .now)))) != nil else { return }
            turnOn()
        }
    }

    private func turnOn() {
        Haptics.play(.turnOn)
        model.play(.turnOn)
        withAnimation(.easeOut(duration: reducesMotion ? 0.4 : TubeWarmth.openingDuration)) { model.finishWelcome() }
    }
}

/// Words that write themselves, as on the screen of an old radar.
private struct LetteringView: View {
    let lettering: Lettering
    /// From 0 to 1.
    let progress: Double

    var body: some View {
        LetteringShape(elements: lettering.elements)
            .trim(from: 0, to: progress)
            .stroke(style: StrokeStyle(lineWidth: lettering.lineWidth, lineCap: .round, lineJoin: .round))
            .frame(width: lettering.size.width, height: lettering.size.height)
            .shadow(color: Color(.flash).opacity(0.7), radius: 7)
    }
}

private struct LetteringShape: Shape {
    let elements: [LineDrawing.Element]

    func path(in rect: CGRect) -> Path { Path(elements) }
}

/// Glows more and more while the user holds it.
private struct PowerSwitch: View {
    let warmth: Double

    var body: some View {
        Image(systemName: "power")
            .font(.system(size: 32, weight: .light))
            .frame(width: 96, height: 96)
            .glassEffect(.regular.tint(Color(.evening(0)).opacity(0.55 * warmth)).interactive(), in: .circle)
            .overlay {
                Circle()
                    .inset(by: -8)
                    .trim(from: 0, to: warmth)
                    .stroke(Color(.evening(0.04)), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .contentShape(.circle)
    }
}

/// The light of the heaters, and in its middle the spot from which the beam will start.
private struct TubeLight: View {
    let center: CGPoint?
    let warmth: Double

    var body: some View {
        GeometryReader { geometry in
            let center = center ?? CGPoint(x: geometry.size.width / 2, y: geometry.size.height * 0.45)
            let amber = Color(.evening(0))
            RadialGradient(
                colors: [amber.opacity(0.5 * warmth), amber.opacity(0.14 * warmth), .clear],
                center: UnitPoint(x: center.x / geometry.size.width, y: center.y / geometry.size.height),
                startRadius: 0,
                endRadius: 60 + 460 * warmth
            )
            Circle()
                .fill(Color(.flash))
                .frame(width: 3 + 5 * warmth, height: 3 + 5 * warmth)
                .shadow(color: Color(.flash), radius: 5 + 16 * warmth)
                .position(center)
        }
        .background(Color(.background))
        .ignoresSafeArea()
    }
}
