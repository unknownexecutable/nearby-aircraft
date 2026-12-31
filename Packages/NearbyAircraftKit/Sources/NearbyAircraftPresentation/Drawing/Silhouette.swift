import Foundation
import NearbyAircraftCore

/// The outline of a type of aircraft from above. It shows what most types of its kind look like, and not every detail of the type.
///
/// Its parts overlap each other. The nose is up, the center is at the origin, and the larger one of the length and the width
/// is 1.
struct Silhouette {
    let elements: [LineDrawing.Element]

    init(of type: AircraftType) {
        let bladeCount = type.bladeCount
        let elements =
            switch type.shape {
            case .flyingWing: Self.flyingWing
            case .airship: Self.airship
            case .balloon: [LineDrawing.Element].circle(around: .zero, radius: 0.5)
            case .parachute: Self.parachute
            case .multirotor: Self.multirotor
            case .tiltingRotors: Planform(.propellerAirliner).outlines + Self.tiltingRotors(bladeCount)
            case .tandemRotors:
                Self.tandemFuselage + Self.rotor(around: CGPoint(x: 0, y: -0.2), radius: 0.3, bladeCount: bladeCount)
                    + Self.rotor(around: CGPoint(x: 0, y: 0.2), radius: 0.3, bladeCount: bladeCount, turn: 0.55)
            case .crossedRotors:
                Self.fuselage + Self.rotor(around: CGPoint(x: -0.05, y: -0.15), radius: 0.5, bladeCount: bladeCount)
                    + Self.rotor(around: CGPoint(x: 0.05, y: -0.15), radius: 0.5, bladeCount: bladeCount, turn: -1)
            default:
                type.airframe == .helicopter
                    ? Self.fuselage + Self.rotor(around: CGPoint(x: 0, y: -0.15), radius: 0.52, bladeCount: bladeCount)
                    : Planform(of: type).outlines
            }
        let points = elements.compactMap(\.end)
        let size = points.reduce(0.5) { max($0, abs($1.x), abs($1.y)) } * 2
        self.elements = elements.map { element in
            element.mapPoints { CGPoint(x: $0.x / size, y: $0.y / size) }
        }
    }

    /// Returns the outline at a place in a picture.
    func elements(around center: CGPoint, size: Double, rotation: Degrees = 0) -> [LineDrawing.Element] {
        let (dx, dy) = (size * cos(rotation * .pi / 180), size * sin(rotation * .pi / 180))
        return elements.map { element in
            element.mapPoints { CGPoint(x: center.x + $0.x * dx - $0.y * dy, y: center.y + $0.x * dy + $0.y * dx) }
        }
    }

    // MARK: Aircraft without a planform

    private static func polygon(_ points: [(Double, Double)]) -> [LineDrawing.Element] {
        points.enumerated().map { index, point in
            index == 0 ? .move(CGPoint(x: point.0, y: point.1)) : .line(CGPoint(x: point.0, y: point.1))
        } + [.close]
    }

    /// Adds the left half of a symmetrical outline.
    private static func symmetrical(_ points: [(Double, Double)]) -> [LineDrawing.Element] {
        polygon(points + points.reversed().filter { $0.0 != 0 }.map { (-$0.0, $0.1) })
    }

    private static let flyingWing = symmetrical([
        (0, -0.2), (0.5, 0.13), (0.445, 0.205), (0.29, 0.1), (0.15, 0.205), (0.085, 0.16), (0, 0.22),
    ])

    private static let airship = StrokeFont.elements(
        ofPath:
            "M0 -.5C.12 -.42 .14 -.2 .14 -.05C.14 .2 .07 .4 0 .5C-.07 .4 -.14 .2 -.14 -.05C-.14 -.2 -.12 -.42 0 -.5Z"
            + "M-.19 .32L.19 .32L.16 .46L-.16 .46Z"
    )

    /// Of a helicopter.
    private static let fuselage = StrokeFont.elements(
        ofPath: "M0 -.42C.1 -.42 .135 -.31 .135 -.19C.135 -.05 .1 .03 .05 .09L.035 .5L-.035 .5L-.05 .09"
            + "C-.1 .03 -.135 -.05 -.135 -.19C-.135 -.31 -.1 -.42 0 -.42ZM-.14 .395L.14 .395L.14 .455L-.14 .455Z"
    )

    private static let tandemFuselage = StrokeFont.elements(
        ofPath: "M0 -.3C.05 -.3 .07 -.26 .07 -.2L.07 .2C.07 .25 .05 .29 0 .29C-.05 .29 -.07 .25 -.07 .2L-.07 -.2"
            + "C-.07 -.26 -.05 -.3 0 -.3Z"
    )

    /// The canopy, and the pilot below it.
    private static let parachute =
        StrokeFont.elements(
            ofPath: "M-.5 .1C-.42 -.06 -.2 -.12 0 -.12C.2 -.12 .42 -.06 .5 .1L.44 .2C.36 .1 .18 .06 0 .06"
                + "C-.18 .06 -.36 .1 -.44 .2Z"
        ) + [LineDrawing.Element].circle(around: CGPoint(x: 0, y: 0.12), radius: 0.045)

    /// Four rotors at the ends of a cross.
    private static let multirotor =
        [LineDrawing.Element].circle(around: .zero, radius: 0.1)
        + rotor(around: .zero, radius: 0.42, bladeCount: 4, turn: .pi / 4)
        + [(-0.3, -0.3), (0.3, -0.3), (0.3, 0.3), (-0.3, 0.3)].flatMap { x, y in
            rotor(around: CGPoint(x: x, y: y), radius: 0.19, bladeCount: 2)
        }

    private static func tiltingRotors(_ bladeCount: Int) -> [LineDrawing.Element] {
        [0.5, -0.5].flatMap { x in
            [LineDrawing.Element].circle(around: CGPoint(x: x, y: -0.13), radius: 0.04)
                + rotor(around: CGPoint(x: x, y: -0.13), radius: 0.33, bladeCount: bladeCount)
        }
    }

    /// - Parameter turn: In radians. The blades should not lie exactly across the fuselage.
    private static func rotor(
        around center: CGPoint,
        radius: Double,
        bladeCount: Int,
        turn: Double = 0.5
    ) -> [LineDrawing.Element] {
        let halfWidth = 0.018
        return (0..<bladeCount).flatMap { index in
            let angle = turn + Double(index) * 2 * .pi / Double(bladeCount)
            let (dx, dy) = (cos(angle), sin(angle))
            func point(_ distance: Double, _ side: Double) -> (Double, Double) {
                (center.x + distance * dx - side * dy, center.y + distance * dy + side * dx)
            }
            return polygon([
                point(0, -halfWidth), point(radius, -halfWidth), point(radius, halfWidth), point(0, halfWidth),
            ])
        }
    }
}

extension LineDrawing.Element {
    /// Where the pen is afterwards.
    var end: CGPoint? {
        switch self {
        case .move(let point), .line(let point), .curve(let point, _, _): point
        case .close: nil
        }
    }
}
