import AVKit
import NearbyAircraftCore
import NearbyAircraftPresentation
import SwiftUI
import UIKit

/// The sky in the direction in which the user holds the device, with everything that flies there.
struct SightScreen: View {
    @Environment(AppModel.self) private var model
    @State private var arePhotosShown = false
    @State private var lastDrag: CGFloat = 0
    @State private var lastMagnification: CGFloat = 1

    private var sight: SightModel { model.sight }

    var body: some View {
        GeometryReader { geometry in
            SightCanvas()
                .background {
                    if sight.isCameraOn {
                        // Darker, so that the drawing is easy to read.
                        CameraPreview(camera: PhoneServices.shared.camera).overlay(.black.opacity(0.3))
                    }
                }
                .contentShape(.rect)
                .gesture(
                    // The compass can be wrong by some degrees, and the user sees where an aircraft or a town really is.
                    DragGesture()
                        .onChanged { drag in
                            sight.moveSky(by: drag.translation.width - lastDrag, on: geometry.size)
                            lastDrag = drag.translation.width
                        }
                        .onEnded { _ in lastDrag = 0 }
                )
                .simultaneousGesture(
                    MagnifyGesture()
                        .onChanged { magnification in
                            sight.zoom(by: magnification.magnification / lastMagnification)
                            lastMagnification = magnification.magnification
                        }
                        .onEnded { _ in lastMagnification = 1 }
                )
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
                .padding()
        }
        .overlay(alignment: .bottom) {
            VStack {
                HintsView()
                if let aircraft = sight.aimedAt { AimedAircraft(address: aircraft) }
                HStack {
                    PhotosButton(arePhotosShown: $arePhotosShown)
                    Spacer()
                    if sight.isCameraOn {
                        Button("Take a photo", systemImage: "camera.shutter.button") { takePhoto() }
                            .font(.largeTitle)
                            .disabled(model.photos.isTakingPhoto)
                    }
                    Spacer()
                    Button(
                        model.settings.usesCamera ? "Camera off" : "Camera on",
                        systemImage: model.settings.usesCamera ? "camera.fill" : "camera"
                    ) {
                        model.settings.usesCamera.toggle()
                    }
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.glass)
            }
            .padding()
        }
        // The sheet does not belong to the button for the photos, which disappears when the user deletes the only one.
        .sheet(isPresented: $arePhotosShown) { PhotosScreen().showsMessages() }
        .animation(.smooth, value: sight.aimedAt)
        .haptic(.lock, trigger: sight.aimedAt)
        .onChange(of: sight.aimedAt) { if sight.aimedAt != nil { model.play(.lock) } }
        // The Camera Control and the volume buttons.
        .onCameraCaptureEvent(isEnabled: sight.isCameraOn && !arePhotosShown) { event in
            if event.phase == .ended { takePhoto() }
        }
        .showsMessages(isOnTop: !arePhotosShown)
        .foregroundTask { await sight.run() }
    }

    private func takePhoto() { Task { await model.takePhoto() } }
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

/// The last photo. It opens the page on which the user sees which aircraft that is. Afterwards, they can take the next one.
private struct PhotosButton: View {
    @Binding var arePhotosShown: Bool
    @Environment(AppModel.self) private var model

    var body: some View {
        if let photo = model.photos.photos.last {
            Button {
                arePhotosShown = true
            } label: {
                Group {
                    if case .loaded(let preview) = photo.preview, let image = UIImage(data: preview) {
                        Image(uiImage: image).resizable().scaledToFill()
                    } else {
                        Image(systemName: "photo").font(.title2)
                    }
                }
                .frame(width: 52, height: 52)
                .clipShape(.rect(cornerRadius: 10))
            }
            .accessibilityLabel("The last photo")
        }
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
                HStack {
                    VStack(alignment: .leading) {
                        Text(flight.track.typeName).font(.headline)
                        Text("\(units.text(altitude: flight.altitude)), \(units.text(speed: flight.track.groundSpeed))")
                        Text("You hear it \(Duration.seconds(flight.skyPosition.soundDelay).formatted(.units())) later")
                            .foregroundStyle(.secondary)
                    }
                    .font(.subheadline)
                    Spacer()
                    if model.isInView(address, at: time) { SightingButton(address: address, isProminent: true) }
                }
                .padding(18)
                .glassEffect(in: .rect(cornerRadius: 30))
            }
        }
    }
}
