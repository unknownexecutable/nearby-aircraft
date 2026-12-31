import NearbyAircraftPresentation
import SwiftUI

/// The radar around the user.
struct ScopeScreen: View {
    @Environment(AppModel.self) private var model

    private var scope: ScopeModel { model.scope }

    var body: some View {
        ZStack {
            Color(.background)
            ScopeCanvas()
        }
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
            if let call = model.scopeCall { ScopeCallView(call: call).padding(.top, scope.captionsHeight + 8) }
        }
        .ignoresSafeArea()
        .overlay(alignment: .bottom) {
            if let step = model.introduction {
                IntroductionPanel(step: step).id(step).padding(.horizontal, 16).transition(.blurReplace)
            }
        }
        .animation(.smooth(duration: 0.5), value: model.introduction)
        .toolbarVisibility(model.introduction == nil ? .automatic : .hidden, for: .tabBar)
        .contentShape(.rect)
        .gesture(SpatialTapGesture(coordinateSpace: .global).onEnded { model.openAircraftOnScope(at: $0.location) })
        .simultaneousGesture(
            MagnifyGesture().onEnded { pinch in
                if pinch.magnification > 1.2 { scope.zoomIn() } else if pinch.magnification < 0.8 { scope.zoomOut() }
            }
        )
        .sensoryFeedback(.selection, trigger: scope.range)
        .onGeometryChange(for: ScopeLayout.Screen.self) { geometry in
            ScopeLayout.Screen(
                size: CGSize(
                    width: geometry.size.width,
                    height: geometry.size.height + geometry.safeAreaInsets.top + geometry.safeAreaInsets.bottom
                ),
                topInset: geometry.safeAreaInsets.top,
                bottomInset: geometry.safeAreaInsets.bottom
            )
        } action: {
            scope.resize(to: $0)
        }
        .foregroundTask { await scope.run() }
    }

    private var controls: some View {
        GlassEffectContainer(spacing: 14) {
            VStack(spacing: 10) {
                if !model.isVisitingFriend {
                    Button("Look up", systemImage: "viewfinder") { model.openSight() }
                }
                Button("Map", systemImage: "map") { model.isMapShown = true }
                Button(
                    model.isVoiceOn ? "Voice off" : "Voice on",
                    systemImage: model.isVoiceOn ? "speaker.wave.2.fill" : "speaker"
                ) {
                    model.isVoiceOn.toggle()
                }
                .contentTransition(.symbolEffect(.replace))
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .controlSize(.large)
        .sensoryFeedback(.selection, trigger: model.isVoiceOn)
        .padding()
        .padding(.bottom, scope.lowerAreaHeight)
    }
}

/// How many people look at the scope together.
private struct ScopeCallView: View {
    let call: ScopeCall

    var body: some View {
        HStack {
            Label("\(call.participantCount) watching", systemImage: "shareplay")
            Button("Leave", systemImage: "xmark", action: call.leave).labelStyle(.iconOnly)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .glassEffect(.regular.interactive())
    }
}
