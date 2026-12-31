import Foundation
import NearbyAircraftCore

/// The way of a sound from an aircraft to the user, seen from above.
///
/// When the user hears an aircraft, it has already flown on.
public struct SoundPicture: Sendable {
    public static let size = CGSize(width: 340, height: 190)

    /// How far the aircraft has flown while the sound was on its way.
    public let flownDistance: NauticalMiles

    private let user: CGPoint
    /// Where the aircraft made the sound.
    private let origin: CGPoint
    /// Where the aircraft was when the user heard it.
    private let destination: CGPoint
    /// From the aircraft to the user, and from the aircraft to the ground, both in points of the picture.
    private let (distance, height): (Double, Double)
    private let aircraft: LineDrawing
    private let color: LineDrawing.Color

    private static let margin = 34.0

    public init(of heard: HeardAircraft) {
        let track = heard.track
        let angle = (track.heading ?? 0) * radiansPerDegree
        flownDistance = (track.groundSpeed.isFinite ? track.groundSpeed : 0) * heard.delay / 3600
        let points = [
            LocalPoint(x: 0, y: 0), heard.position,
            LocalPoint(
                x: heard.position.x + flownDistance * sin(angle),
                y: heard.position.y + flownDistance * cos(angle)
            ),
        ]
        let (x, y) = (points.map(\.x), points.map(\.y))
        let (left, right) = (x.min() ?? 0, x.max() ?? 0)
        let (bottom, top) = (y.min() ?? 0, y.max() ?? 0)
        // If the aircraft is right above the user, everything is close together.
        let scale = min(
            (Self.size.width - 2 * Self.margin) / max(right - left, 0.01),
            (Self.size.height - 2 * Self.margin) / max(top - bottom, 0.01),
            110
        )
        func position(_ point: LocalPoint) -> CGPoint {
            CGPoint(
                x: Self.size.width / 2 + scale * (point.x - (left + right) / 2),
                y: Self.size.height / 2 - scale * (point.y - (bottom + top) / 2)
            )
        }
        (user, origin, destination) = (position(points[0]), position(points[1]), position(points[2]))
        height = scale * heard.altitude / feetPerNauticalMile
        distance = hypot(hypot(user.x - origin.x, user.y - origin.y), height)
        color = .height(.feet(heard.altitude))
        var symbol = LineDrawing()
        if let type = Atlas.bundled.aircraftType(track.type) {
            symbol.add(Silhouette(of: type).elements(around: .zero, size: 30), .silhouette, color)
        } else {
            symbol.add(.circle(around: .zero, radius: 5), .silhouette, color)
        }
        var aircraft = LineDrawing()
        aircraft.add(symbol, rotatedBy: track.heading ?? 0, around: .zero)
        self.aircraft = aircraft
    }

    /// - Parameter progress: 0 when the aircraft makes the sound, and 1 when it reaches the user.
    public func drawing(at progress: Double) -> LineDrawing {
        var drawing = LineDrawing()
        let time = min(progress, 1)
        let position = CGPoint(
            x: origin.x + (destination.x - origin.x) * time,
            y: origin.y + (destination.y - origin.y) * time
        )
        // The sound spreads as a sphere. On the ground, it begins below the aircraft, but only after the time that it needs to
        // get there.
        for (index, opacity) in [0.9, 0.55, 0.35, 0.2].enumerated() {
            let radius = progress * distance - Double(index) * 9
            guard radius > height else { continue }
            let fading = max(0, 1 - max(0, progress - 1) * 2)
            let ring = [LineDrawing.Element].circle(
                around: origin,
                radius: (radius * radius - height * height).squareRoot()
            )
            drawing.add(ring, .line(width: index == 0 ? 1.6 : 1), .flash, opacity: opacity * fading)
        }
        drawing.add(.line(from: origin, to: user), .dashedLine, .flash, opacity: 0.6)
        drawing.add(.circle(around: origin, radius: 3), .line(width: 1.2), color, opacity: 0.8)
        drawing.add(.line(from: origin, to: position), .line(width: 1.6), color, opacity: 0.5)
        drawing.add(aircraft, around: position)

        drawing.add(.circle(around: user, radius: 4), .silhouette, .ink)
        drawing.add(.circle(around: user, radius: 8), .line(width: 1.2), .ink, opacity: 0.7)
        if progress >= 1 {
            let age = min(1, (progress - 1) / 0.4)
            drawing.add(.circle(around: user, radius: 8 + 18 * age), .line(width: 2), .flash, opacity: 1 - age)
        }
        return drawing
    }
}
