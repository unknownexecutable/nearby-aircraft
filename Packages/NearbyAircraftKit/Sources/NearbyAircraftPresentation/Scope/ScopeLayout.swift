import Foundation
import NearbyAircraftCore

/// Where the parts of the scope are on the screen of the device.
public struct ScopeLayout: Sendable, Equatable {
    /// The screen and the parts of it that belong to iOS.
    public struct Screen: Sendable, Equatable {
        let size: CGSize
        let topInset: Double
        let bottomInset: Double
        /// In landscape, the camera is on one side.
        let sideInset: Double

        public init(size: CGSize, topInset: Double, bottomInset: Double, sideInset: Double = 0) {
            self.size = size
            self.topInset = topInset
            self.bottomInset = bottomInset
            self.sideInset = sideInset
        }
    }

    /// The aircraft from above.
    let viewport: ScopeViewport
    /// The aircraft from the side.
    let sideView: CGRect
    /// The aircraft that will fly over the user.
    let list: CGRect
    /// The name of the place.
    let leadingCaption: CGRect
    /// The time and the number of aircraft.
    let trailingCaption: CGRect
    /// Everything below the map.
    let lowerArea: CGRect

    static let margin = 16.0
    static let rowHeight = 18.0
    /// Of the list, with its title.
    static let rowCount = 4

    init(_ screen: Screen, range: NauticalMiles) {
        let size = screen.size
        let margin = screen.sideInset + Self.margin
        let listHeight = Self.rowHeight * Double(Self.rowCount)
        // Even on the smallest screens, most of the room is for the map.
        let sideViewHeight = min(84, 0.1 * size.height)
        let listTop = max(size.height / 2, size.height - screen.bottomInset - listHeight - 8)
        list = CGRect(x: margin, y: listTop, width: size.width - 2 * margin, height: listHeight)
        sideView = CGRect(
            x: screen.sideInset,
            y: listTop - 22 - sideViewHeight,
            width: size.width - 2 * screen.sideInset,
            height: sideViewHeight
        )
        let bounds = CGRect(x: 0, y: 0, width: size.width, height: max(1, sideView.minY - 14))
        lowerArea = CGRect(x: 0, y: bounds.maxY, width: size.width, height: max(0, size.height - bounds.maxY))
        viewport = ScopeViewport(
            bounds: bounds,
            center: CGPoint(x: size.width / 2, y: (min(screen.topInset, bounds.maxY) + bounds.maxY) / 2),
            range: range
        )
        let captionSize = CGSize(width: 0.32 * size.width, height: 40)
        leadingCaption = CGRect(origin: CGPoint(x: margin, y: screen.topInset + 4), size: captionSize)
        trailingCaption = leadingCaption.offsetBy(dx: size.width - 2 * margin - captionSize.width, dy: 0)
    }
}
