import Foundation
import NearbyAircraftCore

/// Where an aircraft is on a map of the sky over the user.
public struct SkyDome: Sendable, Equatable {
    public static let size = CGSize(width: 140, height: 140)
    public let drawing: LineDrawing

    private static let map = SkyMap(center: CGPoint(x: size.width / 2, y: size.height / 2), radius: 54)

    /// - Parameters:
    ///   - type: `nil` if it is unknown.
    ///   - azimuth: The direction in which the user has to look.
    ///   - elevation: Above the horizon.
    ///   - color: Of the aircraft.
    public init(
        with type: AircraftType?,
        azimuth: Degrees,
        elevation: Degrees,
        heading: Degrees?,
        in color: LineDrawing.Color
    ) {
        var drawing = LineDrawing()
        Self.map.draw(in: &drawing, font: StrokeFont(height: 7, lineWidth: 1))
        // The user looks from the middle to the aircraft.
        let place = Self.map.place(toward: azimuth, at: elevation)
        drawing.add(.line(from: Self.map.center, to: place), .dashedLine, .flash, opacity: 0.8)
        drawing.add(.circle(around: Self.map.center, radius: 1.8), .silhouette, .ink)

        drawing.addAircraft(type, heading: heading, at: place, size: 24, in: color)
        self.drawing = drawing
    }
}
