import Foundation
import NearbyAircraftCore

/// Draws the arcs that the beam has left on the screen.
struct EchoDrawing {
    let viewport: ScopeViewport
    let time: Timestamp
    let highlighted: AircraftAddress?

    /// Echoes of about the same brightness are drawn together.
    private struct Group: Hashable, Comparable {
        var brightness: Int
        var isHighlighted: Bool

        var color: LineDrawing.Color { isHighlighted ? .highlight : .ink }

        /// The brightest ones are drawn last, and of these the highlighted one.
        static func < (lhs: Group, rhs: Group) -> Bool {
            lhs.brightness == rhs.brightness ? !lhs.isHighlighted && rhs.isHighlighted : lhs.brightness < rhs.brightness
        }
    }

    private static let brightnessLevelCount = 16.0

    /// - Parameter latest: The last echo of each aircraft. The aircraft will fly along a line from there.
    func add(
        _ echoes: [ScopeDisplay.Echo],
        latest: [ScopeDisplay.Echo],
        to drawing: inout LineDrawing
    ) {
        let courses = latest.flatMap { [LineDrawing.Element].smoothLine(through: $0.course.map(viewport.point)) }
        drawing.add(courses, .line(width: 0.7), .phosphor, opacity: 0.45)

        let latestTimes = Dictionary(uniqueKeysWithValues: latest.map { ($0.track.address, $0.time) })
        var arcs: [Group: [LineDrawing.Element]] = [:]
        var flashes: [Group: [LineDrawing.Element]] = [:]
        for echo in echoes {
            let age = time - echo.time
            // The phosphor flashes when the beam meets it, and then it glows for a while.
            let flash = exp(-age / 0.5)
            let isLatest = latestTimes[echo.track.address] == echo.time
            let brightness = (isLatest ? 0.75 + 0.25 * flash : 0.5 * exp(-age / 14)) * echo.strength
            let arc = arc(of: echo)
            arcs[group(of: echo, brightness), default: []] += arc
            if flash > 0.05 { flashes[group(of: echo, flash), default: []] += arc }
        }
        for (group, elements) in flashes.sorted(by: { $0.key < $1.key }) {
            let brightness = Double(group.brightness) / Self.brightnessLevelCount
            drawing.add(elements, .line(width: 4 + 5 * brightness), group.color, opacity: 0.16 * brightness)
        }
        for (group, elements) in arcs.sorted(by: { $0.key < $1.key }) {
            let brightness = Double(group.brightness) / Self.brightnessLevelCount
            drawing.add(elements, .line(width: 1.5 + 1.1 * brightness), group.color, opacity: brightness)
        }
    }

    /// Puts four corners around echoes that the user should look at.
    func mark(_ echoes: [ScopeDisplay.Echo], in drawing: inout LineDrawing) {
        let (distance, length) = (9.0, 4.0)
        let corners = echoes.flatMap { echo in
            let center = viewport.point(of: echo.position)
            return [(-1, -1), (1, -1), (1, 1), (-1, 1)].flatMap { (x: Double, y: Double) -> [LineDrawing.Element] in
                let corner = CGPoint(x: center.x + x * distance, y: center.y + y * distance)
                return [
                    .move(CGPoint(x: corner.x - x * length, y: corner.y)), .line(corner),
                    .line(CGPoint(x: corner.x, y: corner.y - y * length)),
                ]
            }
        }
        drawing.add(corners, .line(width: 1.1), .ink, opacity: 0.85)
    }

    private func group(of echo: ScopeDisplay.Echo, _ brightness: Double) -> Group {
        Group(
            brightness: Int((brightness * Self.brightnessLevelCount).rounded(.up)),
            isHighlighted: echo.track.address == highlighted
        )
    }

    /// An echo is as wide as the beam, which spreads with the distance.
    private func arc(of echo: ScopeDisplay.Echo) -> [LineDrawing.Element] {
        let distance = echo.position.distance * viewport.pointsPerMile
        let length = (0.045 * distance).clamped(to: 5...10) * echo.track.echoSize / 2
        let direction = echo.position.bearing * radiansPerDegree
        let position = viewport.point(of: echo.position)
        let (dx, dy) = (length * cos(direction), length * sin(direction))
        return .line(
            from: CGPoint(x: position.x - dx, y: position.y - dy),
            to: CGPoint(x: position.x + dx, y: position.y + dy)
        )
    }
}

extension Track {
    /// Larger aircraft reflect more of the beam. A Boeing 737 has a wingspan of 117 feet.
    var echoSize: Double { pow(wingspan / 117, 0.4) }
}
