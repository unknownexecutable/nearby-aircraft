import Foundation
import NearbyAircraftCore

/// The shape of an aircraft from above. The nose is up, the center is at the origin, and the length is 1.
struct Planform {
    /// A pair of wings, or the horizontal tail.
    struct Wing {
        /// Where the wing begins at the fuselage.
        let front: Double
        let rootChord: Double
        let tipChord: Double
        let halfSpan: Double
        /// How far the tip is behind the root.
        let sweep: Double
        /// Closer to the fuselage, the wing of a jet is much wider.
        var kink: (chord: Double, span: Double)?
    }

    /// On both sides, at a distance from the center.
    struct Engine {
        let x: Double
        let front: Double
        let width: Double
        let length: Double
    }

    enum Nose { case round, blunt, sharp }

    private(set) var fuselageWidth: Double
    private(set) var fuselageEnd = 0.5
    private(set) var nose = Nose.round
    private(set) var wing: Wing
    private(set) var tail: Wing?
    /// The lower wing of a biplane, or the small wing at the nose of a canard.
    private(set) var otherWing: Wing?
    private(set) var engines: [Engine] = []
    /// How far two booms that carry the tail are from the center.
    private(set) var boomDistance: Double?
    /// Whether the wing lies on the fuselage.
    private(set) var isHighWing = false

    /// The usual shape of an airframe.
    init(_ airframe: Airframe) {
        switch airframe {
        // A helicopter has no planform. Most light aircraft have a low wing.
        case .helicopter, .lightSingle:
            fuselageWidth = 0.13
            wing = Wing(front: -0.21, rootChord: 0.24, tipChord: 0.15, halfSpan: 0.68, sweep: 0.045)
            tail = Wing(front: 0.34, rootChord: 0.14, tipChord: 0.09, halfSpan: 0.22, sweep: 0.02)
        case .lightTwin:
            fuselageWidth = 0.14
            wing = Wing(front: -0.17, rootChord: 0.2, tipChord: 0.1, halfSpan: 0.64, sweep: 0.04)
            tail = Wing(front: 0.35, rootChord: 0.13, tipChord: 0.08, halfSpan: 0.24, sweep: 0.035)
            engines = [Engine(x: 0.2, front: -0.27, width: 0.085, length: 0.24)]
        case .propellerAirliner:
            (fuselageWidth, isHighWing) = (0.12, true)
            wing = Wing(front: -0.09, rootChord: 0.125, tipChord: 0.075, halfSpan: 0.5, sweep: 0.012)
            tail = Wing(front: 0.415, rootChord: 0.085, tipChord: 0.055, halfSpan: 0.15, sweep: 0.02)
            engines = [Engine(x: 0.15, front: -0.17, width: 0.055, length: 0.22)]
        case .propellerTransport:
            (fuselageWidth, isHighWing) = (0.16, true)
            nose = .blunt
            wing = Wing(front: -0.17, rootChord: 0.165, tipChord: 0.08, halfSpan: 0.67, sweep: 0.03)
            tail = Wing(front: 0.36, rootChord: 0.13, tipChord: 0.08, halfSpan: 0.26, sweep: 0.03)
            engines = [
                Engine(x: 0.165, front: -0.235, width: 0.055, length: 0.17),
                Engine(x: 0.34, front: -0.222, width: 0.055, length: 0.15),
            ]
        case .narrowbody:
            fuselageWidth = 0.115
            wing = Wing(
                front: -0.165,
                rootChord: 0.225,
                tipChord: 0.055,
                halfSpan: 0.455,
                sweep: 0.225,
                kink: (0.13, 0.34)
            )
            tail = Wing(front: 0.375, rootChord: 0.11, tipChord: 0.045, halfSpan: 0.185, sweep: 0.095)
            engines = [Engine(x: 0.135, front: -0.235, width: 0.06, length: 0.13)]
        case .widebody:
            fuselageWidth = 0.11
            wing = Wing(
                front: -0.175,
                rootChord: 0.245,
                tipChord: 0.045,
                halfSpan: 0.45,
                sweep: 0.285,
                kink: (0.13, 0.34)
            )
            tail = Wing(front: 0.375, rootChord: 0.115, tipChord: 0.045, halfSpan: 0.17, sweep: 0.105)
            engines = [Engine(x: 0.145, front: -0.24, width: 0.066, length: 0.125)]
        case .fourEngineAirliner:
            fuselageWidth = 0.105
            wing = Wing(front: -0.2, rootChord: 0.26, tipChord: 0.05, halfSpan: 0.455, sweep: 0.33, kink: (0.14, 0.4))
            tail = Wing(front: 0.37, rootChord: 0.12, tipChord: 0.045, halfSpan: 0.162, sweep: 0.115)
            engines = [
                Engine(x: 0.165, front: -0.175, width: 0.045, length: 0.1),
                Engine(x: 0.29, front: -0.085, width: 0.045, length: 0.1),
            ]
        case .jetTransport:
            fuselageWidth = 0.14
            nose = .blunt
            wing = Wing(front: -0.17, rootChord: 0.23, tipChord: 0.07, halfSpan: 0.49, sweep: 0.235)
            tail = Wing(front: 0.4, rootChord: 0.115, tipChord: 0.055, halfSpan: 0.185, sweep: 0.085)
            engines = [
                Engine(x: 0.155, front: -0.18, width: 0.052, length: 0.12),
                Engine(x: 0.265, front: -0.125, width: 0.052, length: 0.12),
            ]
        case .businessJet:
            fuselageWidth = 0.11
            wing = Wing(front: -0.05, rootChord: 0.235, tipChord: 0.06, halfSpan: 0.475, sweep: 0.235)
            tail = Wing(front: 0.405, rootChord: 0.095, tipChord: 0.05, halfSpan: 0.18, sweep: 0.085)
            engines = [Engine(x: 0.088, front: 0.17, width: 0.058, length: 0.15)]
        case .fighter:
            fuselageWidth = 0.11
            nose = .sharp
            wing = Wing(front: -0.09, rootChord: 0.42, tipChord: 0.08, halfSpan: 0.33, sweep: 0.29)
            tail = Wing(front: 0.33, rootChord: 0.16, tipChord: 0.06, halfSpan: 0.19, sweep: 0.11)
        case .longWing:
            fuselageWidth = 0.1
            nose = .sharp
            wing = Wing(front: -0.07, rootChord: 0.175, tipChord: 0.075, halfSpan: 0.8, sweep: 0.035)
            tail = Wing(front: 0.38, rootChord: 0.11, tipChord: 0.06, halfSpan: 0.2, sweep: 0.02)
        }
    }

    init(of type: AircraftType) {
        self.init(type.airframe)
        let hasRearEngines = type.shape == .rearEngines || type.airframe == .businessJet
        if type.shape == .rearEngines { engines = [Engine(x: 0.072, front: 0.2, width: 0.048, length: 0.14)] }
        if let shape = type.shape { change(to: shape) }
        switch type.engineCount {
        case 8:
            // Two in each nacelle.
            engines = engines.map { Engine(x: $0.x, front: $0.front, width: 0.075, length: 0.1) }
        case 4 where hasRearEngines:
            engines += engines.map { Engine(x: $0.x + 0.052, front: $0.front, width: $0.width, length: $0.length) }
        case 1 where type.airframe == .businessJet: engines = [Engine(x: 0, front: 0.12, width: 0.07, length: 0.2)]
        case ..<4: engines = Array(engines.prefix(1))
        default: break
        }
        // The third engine is in the fin.
        if type.engineCount == 3, type.airframe.isJet {
            engines.append(Engine(x: 0, front: 0.36, width: 0.06, length: 0.16))
        }
    }

    private mutating func change(to shape: AircraftShape) {
        switch shape {
        case .highWing:
            (fuselageWidth, nose, isHighWing) = (0.15, .blunt, true)
            wing = Wing(front: -0.27, rootChord: 0.2, tipChord: 0.135, halfSpan: 0.665, sweep: 0.02, kink: (0.2, 0.5))
            tail = Wing(front: 0.33, rootChord: 0.15, tipChord: 0.1, halfSpan: 0.21, sweep: 0.03)
        case .biplane:
            (fuselageWidth, nose, isHighWing) = (0.13, .blunt, true)
            wing = Wing(front: -0.29, rootChord: 0.17, tipChord: 0.16, halfSpan: 0.64, sweep: 0.01)
            otherWing = Wing(front: -0.18, rootChord: 0.17, tipChord: 0.16, halfSpan: 0.58, sweep: 0.01)
            tail = Wing(front: 0.33, rootChord: 0.15, tipChord: 0.09, halfSpan: 0.21, sweep: 0.03)
        case .glider:
            fuselageWidth = 0.08
            wing = Wing(front: -0.16, rootChord: 0.11, tipChord: 0.04, halfSpan: 1.15, sweep: 0.03)
            tail = Wing(front: 0.39, rootChord: 0.08, tipChord: 0.05, halfSpan: 0.2, sweep: 0.02)
        case .canard:
            (fuselageWidth, fuselageEnd) = (0.13, 0.4)
            wing = Wing(front: 0, rootChord: 0.36, tipChord: 0.09, halfSpan: 0.76, sweep: 0.33, kink: (0.17, 0.3))
            otherWing = Wing(front: -0.4, rootChord: 0.075, tipChord: 0.06, halfSpan: 0.34, sweep: 0.005)
            (tail, engines) = (nil, [])
        case .canardAndTail:
            fuselageWidth = 0.115
            wing = Wing(front: 0.06, rootChord: 0.115, tipChord: 0.05, halfSpan: 0.49, sweep: 0.02)
            otherWing = Wing(front: -0.43, rootChord: 0.05, tipChord: 0.035, halfSpan: 0.13, sweep: 0.005)
            tail = Wing(front: 0.41, rootChord: 0.08, tipChord: 0.045, halfSpan: 0.15, sweep: 0.05)
            engines = [Engine(x: 0.15, front: 0.02, width: 0.055, length: 0.24)]
        case .delta:
            (tail, engines) = (nil, [])
            wing = Wing(front: -0.17, rootChord: 0.6, tipChord: 0.03, halfSpan: 0.31, sweep: 0.55)
        case .canardDelta:
            (tail, engines) = (nil, [])
            wing = Wing(front: -0.1, rootChord: 0.5, tipChord: 0.05, halfSpan: 0.35, sweep: 0.43)
            otherWing = Wing(front: -0.27, rootChord: 0.13, tipChord: 0.03, halfSpan: 0.15, sweep: 0.1)
        case .sweptWing:
            wing = Wing(front: -0.17, rootChord: 0.21, tipChord: 0.1, halfSpan: 0.43, sweep: 0.25)
            tail = Wing(front: 0.33, rootChord: 0.11, tipChord: 0.05, halfSpan: 0.18, sweep: 0.1)
        case .straightWing:
            wing = Wing(front: -0.08, rootChord: 0.18, tipChord: 0.11, halfSpan: 0.46, sweep: 0.04)
            tail = Wing(front: 0.36, rootChord: 0.11, tipChord: 0.07, halfSpan: 0.19, sweep: 0.025)
        case .twinBoom:
            (fuselageWidth, fuselageEnd, boomDistance, engines) = (0.15, 0.22, 0.19, [])
            wing = Wing(front: -0.2, rootChord: 0.17, tipChord: 0.1, halfSpan: 0.63, sweep: 0.03)
            tail = Wing(front: 0.4, rootChord: 0.1, tipChord: 0.09, halfSpan: 0.2, sweep: 0)
        case .enginesOnWing: engines = [Engine(x: 0.146, front: 0.08, width: 0.058, length: 0.16)]
        case .rearEngines, .flyingWing, .tandemRotors, .crossedRotors, .tiltingRotors, .multirotor, .airship, .balloon,
            .parachute:
            break
        }
    }

    /// The closed outlines of all parts, from the lowest to the highest. They overlap each other.
    var outlines: [LineDrawing.Element] {
        let sides = [1.0, -1]
        func outlines(ofEnginesUnderWing isUnderWing: Bool) -> [LineDrawing.Element] {
            engines.filter { isInFrontOfWing($0) == isUnderWing }.flatMap { engine in
                (engine.x == 0 ? [1] : sides).flatMap { outline(of: engine, side: $0) }
            }
        }
        let booms = boomDistance.map { distance in sides.flatMap { outline(ofBoomAt: $0 * distance) } } ?? []
        let body = booms + fuselage
        return outlines(ofEnginesUnderWing: true) + [otherWing, tail].compactMap(\.self).flatMap(Self.outline)
            + (isHighWing ? body + Self.outline(of: wing) : Self.outline(of: wing) + body)
            + outlines(ofEnginesUnderWing: false)
    }

    private func leadingEdge(at engine: Engine) -> Double { wing.front + wing.sweep * engine.x / wing.halfSpan }

    /// Such an engine hangs on the wing.
    private func isInFrontOfWing(_ engine: Engine) -> Bool { engine.x != 0 && engine.front < leadingEdge(at: engine) }

    private func outline(ofBoomAt x: Double) -> [LineDrawing.Element] {
        .roundedRectangle(
            CGRect(x: x - 0.022, y: wing.front - 0.04, width: 0.044, height: 0.54 - wing.front),
            radius: 0.02
        )
    }

    /// The left and the right wing are one outline.
    private static func outline(of wing: Wing) -> [LineDrawing.Element] {
        let (front, half) = (wing.front, wing.halfSpan)
        let tip = front + wing.sweep
        /// The front edge of one side, its rounded tip and its back edge.
        func side(_ sign: Double) -> (start: CGPoint, corner: CGPoint, end: CGPoint, back: [CGPoint]) {
            var back = [CGPoint(x: sign * half * 0.985, y: tip + wing.tipChord)]
            if let kink = wing.kink {
                let y = front + wing.sweep * kink.span + kink.chord + (wing.rootChord - kink.chord) * 0.12
                back.append(CGPoint(x: sign * half * kink.span, y: y))
            }
            return (
                start: CGPoint(x: sign * half * 0.965, y: front + wing.sweep * 0.965),
                corner: CGPoint(x: sign * half, y: tip),
                end: CGPoint(x: sign * half, y: tip + wing.tipChord * 0.4),
                back
            )
        }
        let (right, left) = (side(1), side(-1))
        let root = CGPoint(x: 0, y: front + wing.rootChord)
        // The left side is drawn from the back to the front.
        let back = right.back + [root] + left.back.reversed() + [left.end]
        return [
            .move(CGPoint(x: 0, y: front)), .line(right.start),
            .curve(right.end, control1: right.corner, control2: right.corner),
        ] + back.map { .line($0) } + [.curve(left.start, control1: left.corner, control2: left.corner), .close]
    }

    private var fuselage: [LineDrawing.Element] {
        let radius = fuselageWidth / 2
        let (shoulder, noseLength, noseWidth, noseRound, tailStart) =
            switch nose {
            case .round: (-0.375, 0.055, 0.8, 0.0, 0.16)
            case .blunt: (-0.33, 0.085, 0.8, 0.0, 0.03)
            case .sharp: (-0.12, 0.02, 0.35, 0.1, 0.16)
            }
        // A shorter fuselage has the same nose.
        let scale = (fuselageEnd - tailStart) / (0.5 - tailStart)
        func point(_ x: Double, _ y: Double) -> CGPoint {
            CGPoint(x: x, y: y > tailStart ? tailStart + (y - tailStart) * scale : y)
        }
        return [
            .move(point(0, -0.5)),
            .curve(
                point(radius, shoulder),
                control1: point(radius * noseWidth, -0.5 + noseRound),
                control2: point(radius, -0.5 + noseLength)
            ),
            .line(point(radius, tailStart)),
            .curve(
                point(radius * 0.14, 0.5),
                control1: point(radius, tailStart + 0.15),
                control2: point(radius * 0.3, 0.42)
            ),
            .line(point(-radius * 0.14, 0.5)),
            .curve(
                point(-radius, tailStart),
                control1: point(-radius * 0.3, 0.42),
                control2: point(-radius, tailStart + 0.15)
            ),
            .line(point(-radius, shoulder)),
            .curve(
                point(0, -0.5),
                control1: point(-radius, -0.5 + noseLength),
                control2: point(-radius * noseWidth, -0.5 + noseRound)
            ),
            .close,
        ]
    }

    private func outline(of engine: Engine, side: Double) -> [LineDrawing.Element] {
        let (x, half) = (side * engine.x, engine.width / 2)
        let end = engine.front + engine.length
        let back = isInFrontOfWing(engine) ? max(end, leadingEdge(at: engine) + 0.03) : end
        return [
            .move(CGPoint(x: x - half, y: engine.front)), .line(CGPoint(x: x + half, y: engine.front)),
            .line(CGPoint(x: x + half * 0.8, y: back)),
            .line(CGPoint(x: x - half * 0.8, y: back)), .close,
        ]
    }
}
