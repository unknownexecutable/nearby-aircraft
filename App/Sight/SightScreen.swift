import AVKit
import NearbyAircraftCore
import NearbyAircraftPresentation
import SwiftUI

/// The sky in the direction in which the user holds the device, with everything that flies there.
struct SightScreen: View {
    @Environment(AppModel.self) private var model
    @State private var arePhotosShown = false
    @State private var photoCount = 0
    @State private var lastDrag: CGFloat = 0
    @State private var lastMagnification: CGFloat = 1
    @GestureState private var isMovingSky = false
    @GestureState private var isZooming = false

    private var sight: SightModel { model.sight }

    var body: some View {
        GeometryReader { geometry in
            SightCanvas()
                .background {
                    if sight.isCameraOn {
                        // Darker, so that the drawing is easy to read.
                        CameraPreview(camera: PhoneServices.shared.camera).overlay(.black.opacity(0.3)).overlay {
                            ShutterBlink(count: photoCount)
                        }
                    }
                }
                .contentShape(.rect)
                .gesture(
                    // The compass can be wrong by some degrees, and the user sees where an aircraft or a town really is.
                    DragGesture()
                        .updating($isMovingSky) { _, isMovingSky, _ in isMovingSky = true }
                        .onChanged { drag in
                            // While the user zooms, this is only the first of two fingers.
                            if !isZooming { sight.moveSky(by: drag.translation.width - lastDrag, on: geometry.size) }
                            lastDrag = drag.translation.width
                        }
                )
                .simultaneousGesture(
                    MagnifyGesture()
                        .updating($isZooming) { _, isZooming, _ in isZooming = true }
                        .onChanged { magnification in
                            sight.zoom(by: magnification.magnification / lastMagnification)
                            lastMagnification = magnification.magnification
                        }
                )
                // iOS can also end the gestures, for example when a call comes in.
                .onChange(of: isMovingSky) { if !isMovingSky { lastDrag = 0 } }
                .onChange(of: isZooming) { if !isZooming { lastMagnification = 1 } }
        }
        .background(Color(.background))
        .ignoresSafeArea()
        .accessibilityElement()
        .accessibilityLabel("The sky in front of you")
        .accessibilityChildren { ClosestFlights() }
        .overlay {
            if !sight.isReady { ContentUnavailableView("Hold your iPhone up to the sky", systemImage: "viewfinder") }
        }
        .overlay(alignment: .topTrailing) {
            Button("Close", systemImage: "xmark") { model.isSightShown = false }
                .labelStyle(.iconOnly)
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .controlSize(.large)
                .padding()
        }
        .overlay(alignment: .bottom) {
            // The spacing of the container is smaller, so that the glass of the parts does not flow together.
            GlassEffectContainer(spacing: 8) {
                VStack(spacing: 16) {
                    HintsView()
                    if let aircraft = sight.aimedAt {
                        AimedAircraft(address: aircraft).id(aircraft).transition(.blurReplace)
                    }
                    SightControls(arePhotosShown: $arePhotosShown, takePhoto: takePhoto)
                }
            }
            .padding()
        }
        // The sheet does not belong to the button for the photos, which disappears when the user deletes the only one.
        .sheet(isPresented: $arePhotosShown) { PhotosScreen().showsMessages() }
        .animation(.smooth, value: sight.aimedAt)
        .haptic(.lock, trigger: sight.aimedAt)
        .sensoryFeedback(.impact(weight: .medium), trigger: photoCount)
        .onChange(of: sight.aimedAt) { if sight.aimedAt != nil { model.play(.lock) } }
        // The Camera Control and the volume buttons.
        .onCameraCaptureEvent(isEnabled: sight.isCameraOn && !arePhotosShown) { event in
            if event.phase == .ended { takePhoto() }
        }
        .showsMessages(isOnTop: !arePhotosShown)
        .foregroundTask { await sight.run() }
    }

    private func takePhoto() {
        guard sight.isCameraOn, !model.photos.isTakingPhoto else { return }
        photoCount += 1
        Task { await model.takePhoto() }
    }
}

/// Says what is missing in the picture, and why.
private struct HintsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if !model.sight.isCompassAccurate {
            HintView(text: "The compass is not exact here. Drag sideways until the picture fits.")
        }
        switch model.surroundings {
        case .locationDenied: HintView(text: "Without your location, there are no aircraft.", isPermissionMissing: true)
        case .noConnection, .scene(_, isUpToDate: false):
            HintView(text: "No connection to the aircraft databases")
        case .loading, .scene: EmptyView()
        }
        switch model.sight.camera {
        case .denied: HintView(text: "The app is not allowed to use the camera.", isPermissionMissing: true)
        case .unavailable: HintView(text: "The camera is not available at the moment.")
        case .off, .on: EmptyView()
        }
    }
}

private struct HintView: View {
    let text: LocalizedStringKey
    var isPermissionMissing = false

    var body: some View {
        HStack {
            Text(text)
            if isPermissionMissing { SettingsButton() }
        }
        .font(.footnote)
        .padding()
        .glassEffect()
    }
}

private struct SightCanvas: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let captions = SightCaptions(
            sun: String(localized: "Sun"),
            sunWarning: String(localized: "Do not look at it"),
            moon: String(localized: "Moon")
        )
        TimelineView(.animation(minimumInterval: model.minimumFrameInterval)) { timeline in
            if let snapshot = model.sightSnapshot(at: model.clock.timestamp(of: timeline.date)) {
                Canvas { @Sendable [renderer = model.sight.renderer] context, size in
                    if let sky = snapshot.sky(on: size) {
                        let stops = sky.stops.map { Gradient.Stop(color: Color($0.color), location: $0.location) }
                        context.fill(
                            Path(CGRect(origin: .zero, size: size)),
                            with: .linearGradient(Gradient(stops: stops), startPoint: sky.start, endPoint: sky.end)
                        )
                    }
                    context.draw(renderer.frame(of: snapshot, size: size, captions).drawing)
                }
            }
        }
    }
}

/// What is in the middle of the sight, and the button that adds it to the collection.
private struct AimedAircraft: View {
    let address: AircraftAddress
    @Environment(AppModel.self) private var model

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            let time = model.clock.timestamp(of: timeline.date)
            if let flight = model.ownScene?.nearbyFlight(address, at: time) {
                let units = model.settings.units
                VStack(spacing: 14) {
                    HStack(spacing: 12) {
                        AircraftSymbolView(track: flight.track, altitude: flight.altitude)
                        VStack(alignment: .leading) {
                            Text(flight.track.typeName).font(.headline)
                            Text(
                                "\(units.text(altitude: flight.altitude)), \(units.text(speed: flight.track.groundSpeed))"
                            )
                            let delay = Duration.seconds(flight.skyPosition.soundDelay).formatted(.units())
                            Text("You hear it \(delay) later").foregroundStyle(.secondary)
                        }
                        .font(.subheadline)
                        .monospacedDigit()
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .accessibilityElement(children: .combine)
                    // At its full width, a thumb also finds it when the arm is stretched out.
                    if model.isInView(address, at: time) {
                        SightingButton(address: address, isProminent: true).buttonSizing(.flexible)
                    }
                }
                .padding(18)
                .glassEffect(in: .rect(cornerRadius: 34))
            }
        }
    }
}
