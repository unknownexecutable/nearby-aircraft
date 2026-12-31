import CoreGraphics
import NearbyAircraftPresentation
import UIKit

/// Draws a picture layer by layer in the background.
actor DayPictureCanvas {
    /// `nil` if there is not enough memory.
    private let context: CGContext?
    private var layers: ArraySlice<LineDrawing>

    /// In pixels per point.
    private static let scale = 3.0

    init(_ picture: DayPicture) {
        let size = CGSize(width: DayPicture.size.width * Self.scale, height: DayPicture.size.height * Self.scale)
        let context = CGContext(
            data: nil,
            width: Int(size.width),
            height: Int(size.height),
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        )
        // The origin of Core Graphics is in the lower left corner.
        context?.translateBy(x: 0, y: size.height)
        context?.scaleBy(x: Self.scale, y: -Self.scale)
        self.context = context
        layers = picture.layers[...]
    }

    /// Returns the picture so far, or `nil` if it is complete.
    func drawNextLayer() -> (image: UIImage, isLast: Bool)? {
        guard let context, let layer = layers.popFirst() else { return nil }
        context.draw(layer)
        return context.makeImage().map { (UIImage(cgImage: $0, scale: Self.scale, orientation: .up), layers.isEmpty) }
    }
}
