import Foundation
import NearbyAircraftCore

/// How far the app looks around the user, as a small radar with everything that is in the air there. North is up.
public struct RangeDial: Sendable {
    private struct Echo: Sendable {
        let type: AircraftType?
        let heading: Degrees?
        let direction: Degrees
        let distance: NauticalMiles
        let color: LineDrawing.Color
    }

    public static let size = CGSize(width: 240, height: 240)
    private static let center = CGPoint(x: size.width / 2, y: size.height / 2)
    private static let radius = 106.0

    private let echoes: [Echo]

    /// - Parameter closest: The only one that is red.
    public init(_ flights: [NearbyFlight], closest: AircraftAddress?) {
        echoes = flights.map { flight in
            Echo(
                type: Atlas.bundled.aircraftType(flight.track.type),
                heading: flight.track.heading,
                direction: flight.skyPosition.azimuth,
                distance: flight.distance,
                color: flight.id == closest ? .highlight : .height(flight.altitude)
            )
        }
    }

    /// Returns how many aircraft are within a range.
    public func count(within range: NauticalMiles) -> Int { echoes.count { $0.distance <= range } }

    /// - Parameter range: Lies between two settings while the dial moves from one to the other.
    public func drawing(range: NauticalMiles) -> LineDrawing {
        var drawing = LineDrawing()
        for distance in AppSettings.radii.map(Double.init) where distance < range {
            let radius = Self.radius * distance / range
            // Rings that almost touch the edge or the middle would only disturb.
            guard (12...Self.radius - 3).contains(radius) else { continue }
            drawing.add(.circle(around: Self.center, radius: radius), .line(width: 0.8), .ink, opacity: 0.25)
        }
        drawing.add(.circle(around: Self.center, radius: Self.radius), .line(width: 1.4), .ink, opacity: 0.7)
        for direction in stride(from: 0.0, to: 360, by: 10) {
            let length = direction.truncatingRemainder(dividingBy: 30) == 0 ? 8.0 : 4
            let start = Self.point(toward: direction, radius: Self.radius + 3)
            let end = Self.point(toward: direction, radius: Self.radius + 3 + length)
            drawing.add(.line(from: start, to: end), .line(width: 1), .ink, opacity: 0.5)
        }
        let (x, y) = (Self.center.x, Self.center.y)
        let cross: [LineDrawing.Element] =
            .line(from: CGPoint(x: x - 5, y: y), to: CGPoint(x: x + 5, y: y))
            + .line(from: CGPoint(x: x, y: y - 5), to: CGPoint(x: x, y: y + 5))
        drawing.add(cross, .line(width: 1.2), .flash)
        // In a larger range, there are more of them.
        let size = 15 - 3 * max(0, log2(range / 25))
        // The closest ones are on top.
        for echo in echoes.reversed() where echo.distance <= range {
            let place = Self.point(toward: echo.direction, radius: Self.radius * echo.distance / range)
            drawing.addAircraft(echo.type, heading: echo.heading, at: place, size: size, in: echo.color)
        }
        return drawing
    }

    private static func point(toward direction: Degrees, radius: Double) -> CGPoint {
        let angle = direction * radiansPerDegree
        return CGPoint(x: center.x + radius * sin(angle), y: center.y - radius * cos(angle))
    }
}
