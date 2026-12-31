import NearbyAircraftPresentation
import UIKit

extension CardFace {
    /// Draws the card as a picture, to share it, or to show it outside of the app.
    ///
    /// - Parameter scale: In pixels per point.
    func picture(with photo: UIImage? = nil, scale: Double = 4) -> UIImage {
        // SwiftUI draws with the GPU, which iOS does not allow in the background.
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            context.cgContext.draw(drawing)
            context.cgContext.draw(stamp)
            if let photo, let photoFrame, let place = placement(ofPhoto: photo.size) {
                context.clip(to: photoFrame)
                photo.draw(in: place)
            }
        }
    }
}
