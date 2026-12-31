import Foundation
import NearbyAircraftCore

/// The aircraft from the south, below the map and on the same scale from left to right.
struct SideView {
    let frame: CGRect
    let viewport: ScopeViewport
    let units: UnitSystem

    private static let maximumAltitude: Feet = 42_000
    /// The altitudes of the lines, in round numbers.
    private var levels: [Feet] { units == .metric ? [3000 / 0.3048, 9000 / 0.3048] : [10_000, 30_000] }
    private static let font = StrokeFont(height: 8.2, lineWidth: 1.05)
    /// An aircraft that flies to the right, with a length of 1.
    private static let outline = StrokeFont.elements(
        ofPath:
            "M.52 .02C.48 -.03 .42 -.045 .35 -.045L-.32 -.045L-.43 -.175L-.5 -.175L-.46 -.02C-.42 .02 -.34 .04 -.2 .045"
            + "L.38 .045C.46 .045 .51 .04 .52 .02ZM.1 .03L-.04 .03L-.2 .11L-.09 .11Z"
    )
    private static let aircraftLength = 14.5

    /// Low altitudes, where most aircraft climb and descend, get more room than high ones.
    private func y(of altitude: Feet) -> Double {
        frame.maxY - frame.height * (altitude.clamped(to: 0...Self.maximumAltitude) / Self.maximumAltitude).squareRoot()
    }

    private func addScale(to drawing: inout LineDrawing) {
        for level in levels {
            let line = [LineDrawing.Element].line(
                from: CGPoint(x: frame.minX, y: y(of: level)),
                to: CGPoint(x: frame.maxX, y: y(of: level))
            )
            drawing.add(line, .dashedLine, .evening(EveningSky.position(of: level)), opacity: 0.45)
        }
        drawing.add(
            .line(from: CGPoint(x: frame.minX, y: frame.maxY), to: CGPoint(x: frame.maxX, y: frame.maxY)),
            .line(width: 0.9),
            .phosphor,
            opacity: 0.85
        )
        // The ground, as in a technical drawing.
        let hatching = stride(from: frame.minX, to: frame.maxX, by: 4.5).flatMap { x in
            [LineDrawing.Element].line(
                from: CGPoint(x: x, y: frame.maxY + 4.2),
                to: CGPoint(x: x + 4, y: frame.maxY + 0.6)
            )
        }
        drawing.add(hatching, .line(width: 0.6), .phosphor, opacity: 0.28)
    }

    func add(_ echoes: [ScopeDisplay.Echo], highlighted: AircraftAddress?, to drawing: inout LineDrawing) {
        addScale(to: &drawing)
        let aircraft = echoes.compactMap { echo -> (echo: ScopeDisplay.Echo, position: CGPoint)? in
            guard let altitude = echo.altitude.feet else { return nil }
            let position = CGPoint(x: viewport.point(of: echo.position).x, y: y(of: altitude))
            return frame.insetBy(dx: 8, dy: -1).contains(position) ? (echo, position) : nil
        }
        addLabels(avoiding: aircraft.map(\.position), to: &drawing)
        let stems = aircraft.flatMap { _, position in
            [LineDrawing.Element].line(
                from: CGPoint(x: position.x, y: position.y + 3),
                to: CGPoint(x: position.x, y: frame.maxY)
            )
        }
        drawing.add(stems, .line(width: 0.6, isRounded: false), .phosphor, opacity: 0.3)
        // The highlighted one is in front of the others.
        let (front, back) = (
            aircraft.filter { $0.echo.track.address == highlighted },
            aircraft.filter { $0.echo.track.address != highlighted }
        )
        for (echo, position) in back + front {
            let color = echo.track.address == highlighted ? LineDrawing.Color.highlight : .height(echo.altitude)
            drawing.add(Self.outline(of: echo.track, at: position), .area, color)
        }
    }

    /// Writes the altitudes of the lines where no aircraft is.
    private func addLabels(avoiding positions: [CGPoint], to drawing: inout LineDrawing) {
        for level in levels {
            let text = units.scopeText(altitude: level)
            let size = CGSize(width: Self.font.width(of: text), height: Self.font.height)
            let last = frame.maxX - ScopeLayout.margin - size.width
            let x = stride(from: frame.minX + ScopeLayout.margin, to: last, by: 9).first { x in
                let label = CGRect(origin: CGPoint(x: x, y: y(of: level) - size.height / 2), size: size)
                return !positions.contains(where: label.insetBy(dx: -11, dy: -7).contains)
            }
            let origin = CGPoint(x: x ?? frame.minX + ScopeLayout.margin, y: y(of: level) - size.height / 2)
            drawing.add(
                .roundedRectangle(CGRect(origin: origin, size: size).insetBy(dx: -4, dy: -2), radius: 1),
                .area,
                .background
            )
            drawing.write(text, at: origin, in: Self.font, .dimmedInk)
        }
    }

    private static func outline(of track: Track, at position: CGPoint) -> [LineDrawing.Element] {
        let direction: Double = sin((track.heading ?? 90) * radiansPerDegree) < 0 ? -1 : 1
        let tilt = (-track.verticalRate / 4200).clamped(to: -0.35...0.35) * direction
        let (dx, dy) = (aircraftLength * cos(tilt), aircraftLength * sin(tilt))
        return outline.map { element in
            element.mapPoints { point in
                CGPoint(
                    x: position.x + direction * point.x * dx - point.y * dy,
                    y: position.y + direction * point.x * dy + point.y * dx
                )
            }
        }
    }
}
