import NearbyAircraftPresentation
import SwiftUI
import UIKit

/// The last photo, the shutter in the middle, and the switch of the camera.
struct SightControls: View {
    @Binding var arePhotosShown: Bool
    let takePhoto: @MainActor () -> Void
    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack {
            if model.sight.isCameraOn {
                Button("Take a photo", action: takePhoto)
                    .buttonStyle(ShutterStyle())
                    .accessibilityLabel("Take a photo")
                    .disabled(model.photos.isTakingPhoto)
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
            HStack {
                LastPhoto(arePhotosShown: $arePhotosShown)
                Spacer()
                cameraSwitch
            }
        }
        .animation(.smooth, value: model.sight.isCameraOn)
        .animation(.snappy, value: model.photos.photos.last?.id)
    }

    private var cameraSwitch: some View {
        Button {
            model.settings.usesCamera.toggle()
        } label: {
            Label(
                model.settings.usesCamera ? "Camera off" : "Camera on",
                systemImage: model.settings.usesCamera ? "camera.fill" : "camera"
            )
            .labelStyle(.iconOnly)
            .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .controlSize(.large)
        .sensoryFeedback(.selection, trigger: model.settings.usesCamera)
    }
}

/// The button of a camera. The disc in the ring of glass gives way to the finger, and grows again when the photo is taken.
private struct ShutterStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let isDown = configuration.isPressed || !isEnabled
        Circle()
            .fill(Color(.ink))
            .frame(width: 58, height: 58)
            .scaleEffect(isDown ? 0.82 : 1)
            .frame(width: 76, height: 76)
            .glassEffect(.regular.interactive(), in: .circle)
            .contentShape(.circle)
            .animation(.spring(duration: 0.3, bounce: 0.45), value: isDown)
    }
}

/// It opens the page on which the user sees which aircraft that is. Afterwards, they can take the next one.
private struct LastPhoto: View {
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
                .clipShape(.rect(cornerRadius: 14))
                .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(Color(.ink).opacity(0.7), lineWidth: 1.5) }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("The last photo")
            .id(photo.id)
            .transition(.scale(scale: 1.6).combined(with: .opacity))
        }
    }
}

/// The picture of the camera goes dark for a moment when a photo is taken.
struct ShutterBlink: View {
    /// How many photos the user has taken.
    let count: Int

    var body: some View {
        Color.black
            .keyframeAnimator(initialValue: 0.0, trigger: count) { content, opacity in
                content.opacity(opacity)
            } keyframes: { _ in
                LinearKeyframe(1, duration: 0.05)
                LinearKeyframe(0, duration: 0.25)
            }
            .allowsHitTesting(false)
    }
}
