import Foundation
import NearbyAircraftCore

extension LineDrawing {
    /// Adds an aircraft from above. Its dark edge sets it apart from the lines below it.
    ///
    /// - Parameter type: If it is not known, there is a dot.
    mutating func addAircraft(
        _ type: AircraftType?,
        heading: Degrees?,
        at place: CGPoint,
        size: Double,
        in color: Color
    ) {
        let elements =
            type.map { Silhouette(of: $0).elements(around: .zero, size: size) }
            ?? .circle(around: .zero, radius: size / 5)
        var symbol = LineDrawing()
        symbol.add(elements, .line(width: 3), .background)
        symbol.add(elements, .silhouette, color)
        add(symbol, rotatedBy: heading ?? 0, around: place)
    }
}
