import NearbyAircraftPresentation
import SwiftUI

/// The radar around the user.
struct ScopeScreen: View {
    @Environment(AppModel.self) private var model
    /// Whether a finger moves over the map.
    @GestureState private var isTurningBeam = false

    private var scope: ScopeModel { model.scope }

    var body: some View {
        ZStack {
            Color(.background)
            ScopeCanvas()
        }
        .contentShape(.rect)
        // Before the overlays. Otherwise, a tap on a text would open the aircraft below it.
        .gesture(SpatialTapGesture(coordinateSpace: .global).onEnded { model.openAircraftOnScope(at: $0.location) })
        // Everything that follows remains an element of its own.
        .accessibilityElement()
        .accessibilityLabel("Radar")
        .accessibilityValue(model.settings.units.text(distance: scope.range))
        .accessibilityAdjustableAction { direction in
            if direction == .increment { scope.zoomIn() } else { scope.zoomOut() }
        }
        .accessibilityChildren { ClosestFlights() }
        .overlay {
            if !scope.isReady, model.introduction == nil { SurroundingsPlaceholder(surroundings: model.surroundings) }
        }
        .overlay(alignment: .bottomTrailing) {
            if model.introduction == nil { controls }
        }
        .overlay(alignment: .top) {
            Group {
                if let call = model.scopeCall {
                    ScopeCallView(call: call)
                } else if model.showsBeamHint {
                    BeamHint().transition(.blurReplace)
                }
            }
            .padding(.top, scope.captionsHeight + 8)
        }
        .ignoresSafeArea()
        .overlay(alignment: .bottom) {
            if let step = model.introduction {
                IntroductionPanel(step: step).id(step).padding(.horizontal, 16).transition(.blurReplace)
            }
        }
        .animation(.smooth(duration: 0.5), value: model.introduction)
        .animation(.smooth, value: model.showsBeamHint)
        .contentShape(.rect)
        .simultaneousGesture(
            DragGesture(minimumDistance: 12, coordinateSpace: .global)
                .updating($isTurningBeam) { _, isTurningBeam, _ in isTurningBeam = true }
                .onChanged { model.turnBeam(from: $0.startLocation, to: $0.location) }
        )
        // iOS can also end the gesture, for example when a call comes in.
        .onChange(of: isTurningBeam) { if !isTurningBeam { letGoOfBeam() } }
        .simultaneousGesture(
            MagnifyGesture()
                // The first of the two fingers has seemed to turn the beam.
                .onChanged { _ in scope.letGoOfBeam(isFingerLifted: false) }
                .onEnded { pinch in
                    if pinch.magnification > 1.2 {
                        scope.zoomIn()
                    } else if pinch.magnification < 0.8 {
                        scope.zoomOut()
                    }
                }
        )
        // One for every five seconds of the sky, and a stronger one for a whole minute.
        .sensoryFeedback(trigger: Int(scope.turnCount * 12)) { _, count in
            guard scope.isBeamHeld else { return nil }
            return count.isMultiple(of: 12) ? .impact(weight: .medium) : .selection
        }
        .sensoryFeedback(trigger: scope.isBeamAtEnd) { _, isAtEnd in isAtEnd ? .impact(weight: .heavy) : nil }
        // The slider in the settings has its own.
        .sensoryFeedback(trigger: scope.range) { _, _ in model.page == nil ? .selection : nil }
        .foregroundTask { await scope.run() }
    }

    private func letGoOfBeam() {
        let count = scope.turnCount
        scope.letGoOfBeam()
        if count > 0 { Haptics.play(.runBack(afterTurns: count)) }
    }

    private var controls: some View {
        @Bindable var model = model
        return SideButtons {
            if !model.isVisitingFriend {
                Button("Look up", systemImage: "viewfinder") { model.openSight() }
            }
            Button("Map", systemImage: "map") { model.isMapShown = true }
            Menu {
                Picker("Listen to the sky", selection: $model.radarSound) {
                    ForEach(RadarSound.allCases, id: \.self) { sound in
                        Label {
                            Text(sound.name)
                        } icon: {
                            Image(systemName: sound.symbolName)
                        }.tag(sound)
                    }
                }
                .pickerStyle(.inline)
            } label: {
                Label("Listen", systemImage: model.radarSound.symbolName)
                    .contentTransition(.symbolEffect(.replace))
            }
            .menuOrder(.fixed)
            .accessibilityValue(Text(model.radarSound.name))
        }
        .sensoryFeedback(.selection, trigger: model.radarSound)
        .padding()
        .padding(.bottom, scope.lowerAreaHeight)
        .padding(.trailing, scope.sideInset)
    }
}

/// Round buttons of glass at the edge of the radar and of the map.
struct SideButtons<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    var body: some View {
        // In landscape, a column would be higher than the screen.
        let layout =
            verticalSizeClass == .compact ? AnyLayout(HStackLayout(spacing: 10)) : AnyLayout(VStackLayout(spacing: 10))
        // The spacing of the container is smaller, so that the glass of the buttons does not flow together.
        GlassEffectContainer(spacing: 8) { layout { content } }
            .labelStyle(.iconOnly)
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .controlSize(.large)
    }
}

/// Nobody would find out by themselves that the beam can be turned.
private struct BeamHint: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Button {
            model.dismissBeamHint()
        } label: {
            Label("Turn the beam with a finger to look ahead", systemImage: "hand.draw")
                .font(.subheadline)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive())
    }
}

/// How many people look at the scope together.
private struct ScopeCallView: View {
    let call: ScopeCall

    var body: some View {
        HStack {
            Label("\(call.participantCount) watching", systemImage: "shareplay")
            Button("Leave", systemImage: "xmark", action: call.leave).labelStyle(.largeIcon())
        }
        .padding(.leading, 16)
        .glassEffect(.regular.interactive())
    }
}

/// Only the symbol, in an area that a finger can hit. A frame around the button would not react.
struct LargeIconStyle: LabelStyle {
    let size: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        Label(configuration).labelStyle(.iconOnly).frame(width: size, height: size).contentShape(.rect)
    }
}

extension LabelStyle where Self == LargeIconStyle {
    static func largeIcon(_ size: CGFloat = 44) -> LargeIconStyle { LargeIconStyle(size: size) }
}
