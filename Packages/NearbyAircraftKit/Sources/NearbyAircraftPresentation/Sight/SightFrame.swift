import Foundation
import NearbyAircraftCore

/// What the user sees in the sight at a point in time.
public struct SightFrame: Sendable {
    public private(set) var drawing = LineDrawing()
    private let snapshot: SightSnapshot
    private let projection: SightProjection
    private var memory: SightMemory

    /// Of the circle in the middle.
    static let radius = 34.0
    private static let landmarkFont = StrokeFont(height: 8, lineWidth: 0.95)
    /// Has to be legible in the sun.
    private static let textFont = StrokeFont(height: 9.6, lineWidth: 1.35)
    private static let lineHeight = textFont.height + 4

    init(of snapshot: SightSnapshot, size: CGSize, _ captions: SightCaptions, memory: inout SightMemory) {
        self.snapshot = snapshot
        self.memory = memory
        projection = SightProjection(snapshot.attitude, size: size, fieldOfView: snapshot.fieldOfView)
        SkyScale(projection: projection, isOnPicture: snapshot.isOnPicture).add(to: &drawing)
        addLandmarks()
        addCelestialBodies(captions)
        addAircraft()
        addReticle()
        if snapshot.isOnPicture { drawing = drawing.withShadow(width: 2.6) }
        memory = self.memory
    }

    /// Writes the names of towns and airports below the scale of the horizon.
    private mutating func addLandmarks() {
        var grid = OccupancyGrid(projection.size)
        for landmark in snapshot.landmarks {
            guard let text = StrokeFont.supported(landmark.name) else { continue }
            let size = CGSize(width: Self.landmarkFont.width(of: text), height: Self.landmarkFont.height)
            // Two rows, so that neighbors have room.
            let points = [-4.0, -5.4].compactMap {
                projection.point(toward: SIMD3(azimuth: landmark.azimuth, elevation: $0))
            }
            let frames = points.map { CGRect(origin: CGPoint(x: $0.x - size.width / 2, y: $0.y), size: size) }
            guard let frame = frames.first(where: { grid.isFree($0.insetBy(dx: -5, dy: -3)) }) else { continue }
            grid.occupy(frame.insetBy(dx: -5, dy: -3))
            let mark = projection.line(
                through: [-2.8, -3.7].map { SIMD3(azimuth: landmark.azimuth, elevation: $0) }
            )
            drawing.add(mark, .line(width: 0.8), .phosphor, opacity: 0.8)
            drawing.write(text, at: frame.origin, in: Self.landmarkFont, .dimmedInk, opacity: 0.85)
        }
    }

    private mutating func addCelestialBodies(_ captions: SightCaptions) {
        guard let location = snapshot.scene?.area.center else { return }
        for (body, lines) in [(CelestialBody.sun, [captions.sun, captions.sunWarning]), (.moon, [captions.moon])] {
            let position = body.position(from: location, at: snapshot.date)
            guard position.elevation > 0,
                let point = projection.point(
                    toward: SIMD3(azimuth: position.azimuth, elevation: position.elevation)
                ), projection.bounds.contains(point)
            else { continue }
            let color: LineDrawing.Color = snapshot.isOnPicture ? .ink : body == .sun ? .evening(0.08) : .flash
            drawing.add(.circle(around: point, radius: 9), .area, .background)
            drawing.add(.circle(around: point, radius: 9), .line(width: 1.4), color)
            if body == .sun { drawing.add(.circle(around: point, radius: 3), .area, color) }
            for (index, line) in lines.enumerated() {
                drawing.write(
                    line,
                    at: CGPoint(x: point.x, y: point.y + 15 + 12 * Double(index)),
                    in: Self.landmarkFont,
                    .dimmedInk,
                    alignment: .center,
                    haloWidth: 4
                )
            }
        }
    }

    // MARK: Aircraft

    private mutating func addAircraft() {
        guard let scene = snapshot.scene else { return }
        var grid = OccupancyGrid(projection.size)
        grid.occupy(CGRect(origin: projection.center, size: .zero).insetBy(dx: -Self.radius, dy: -Self.radius))
        // Of the scale below the horizon.
        for azimuth in stride(from: 0, to: 360, by: 0.5) {
            guard let point = projection.point(toward: SIMD3(azimuth: azimuth, elevation: -0.5)) else { continue }
            grid.occupy(CGRect(x: point.x - 6, y: point.y - 3, width: 12, height: 26))
        }
        let aircraft = scene.flights.compactMap { flight in
            SightedAircraft(flight, at: snapshot.time, observerAltitude: scene.groundElevation).map { (flight, $0) }
        }
        var visible: [(aircraft: SightedAircraft, point: CGPoint)] = []
        for (flight, aircraft) in aircraft {
            guard let point = projection.point(toward: aircraft.direction),
                projection.bounds.insetBy(dx: -30, dy: -30).contains(point)
            else { continue }
            visible.append((aircraft, point))
            let half = aircraft.drawnSize / 2
            let frame = CGRect(origin: point, size: .zero).insetBy(dx: -half, dy: -half)
            grid.occupy(frame)
            let course = SightedAircraft.course(
                of: flight,
                from: snapshot.time,
                observerAltitude: scene.groundElevation
            )
            // On a picture, the line begins where it does not cover the aircraft any more.
            let visibleCourse = course.drop { direction in
                snapshot.isOnPicture && projection.point(toward: direction).map(frame.contains) ?? false
            }
            drawing.add(
                projection.line(through: visibleCourse),
                .line(width: 0.8),
                snapshot.isOnPicture ? .phosphor : .flash,
                opacity: 0.5
            )
        }
        // The closest ones are in front of the others.
        for (aircraft, point) in visible.sorted(by: {
            $0.aircraft.position.slantRange > $1.aircraft.position.slantRange
        }) { addSymbol(of: aircraft, at: point) }
        for (aircraft, point) in visible.sorted(by: { rank($0) < rank($1) }) {
            addText(about: aircraft, at: point, in: &grid)
        }
        if let guide = aircraft.first(where: { $0.1.track.address == snapshot.guide })?.1 { addArrow(to: guide) }
    }

    private mutating func addSymbol(of aircraft: SightedAircraft, at point: CGPoint) {
        let color: LineDrawing.Color =
            aircraft.track.address == snapshot.highlighted
            ? .highlight : snapshot.isOnPicture ? .ink : .height(aircraft.altitude)
        if snapshot.isOnPicture {
            // The aircraft itself is in the picture.
            let half = 0.5 * aircraft.drawnSize
            let frame = CGRect(origin: point, size: .zero).insetBy(dx: -half, dy: -half)
            drawing.add(.corners(of: frame, length: 0.3 * half), .line(width: 1.4), color)
        } else {
            let outlines = memory.model(of: aircraft.track).outlines(
                in: projection,
                toward: aircraft.direction,
                aircraft.pose,
                size: aircraft.drawnSize
            )
            for outline in outlines { drawing.add(outline, .silhouette, color) }
        }
    }

    /// The text of the aircraft in the middle comes first, and then those of the closest ones.
    private func rank(_ item: (aircraft: SightedAircraft, point: CGPoint)) -> Double {
        item.aircraft.track.address == snapshot.aimedAt ? 0 : item.aircraft.position.slantRange
    }

    private mutating func addText(about aircraft: SightedAircraft, at point: CGPoint, in grid: inout OccupancyGrid) {
        let id = aircraft.track.address
        let text = AircraftText(aircraft.track, aircraft.altitude, snapshot.units)
        let distance = snapshot.units.scopeText(distance: aircraft.position.slantRange)
        let lines = [
            [text.name, text.type].filter { !$0.isEmpty }.joined(separator: " "), "\(distance) \(text.values)",
        ]
        let size = CGSize(
            width: lines.map(Self.textFont.width).max() ?? 0,
            height: Self.lineHeight + Self.textFont.height
        )
        let frame: CGRect
        if id == snapshot.aimedAt {
            let origin = CGPoint(x: projection.center.x - size.width / 2, y: projection.center.y + Self.radius + 16)
            let below = CGRect(origin: origin, size: size)
            // If the user aims low, the scale of the horizon is there.
            frame = grid.isFree(below) ? below : below.offsetBy(dx: 0, dy: -2 * (Self.radius + 16) - size.height)
        } else {
            let place = memory.textSides.place(
                textOf: id,
                size,
                beside: point,
                distance: aircraft.drawnSize / 2 + 10,
                in: grid
            )
            guard let place else { return }
            frame = place
        }
        grid.occupy(frame.insetBy(dx: -4, dy: -4))
        let color: LineDrawing.Color = id == snapshot.highlighted ? .highlight : .ink
        for (index, line) in lines.enumerated() {
            let origin = CGPoint(x: frame.minX, y: frame.minY + Double(index) * Self.lineHeight)
            drawing.write(line, at: origin, in: Self.textFont, color, haloWidth: 4)
        }
    }

    // MARK: Reticle

    private mutating func addReticle() {
        let center = projection.center
        let isAiming = snapshot.aimedAt != nil
        let color: LineDrawing.Color = isAiming ? .flash : .ink
        drawing.add(
            .circle(around: center, radius: Self.radius),
            .line(width: isAiming ? 1.6 : 1),
            color,
            opacity: isAiming ? 1 : 0.55
        )
        func point(_ direction: SIMD2<Double>, _ distance: Double) -> CGPoint {
            CGPoint(x: center.x + direction.x * distance, y: center.y + direction.y * distance)
        }
        let directions: [SIMD2<Double>] = [SIMD2(1, 0), SIMD2(-1, 0), SIMD2(0, 1), SIMD2(0, -1)]
        let marks = directions.flatMap { direction in
            [LineDrawing.Element].line(from: point(direction, Self.radius), to: point(direction, Self.radius + 8))
        }
        drawing.add(marks, .line(width: isAiming ? 1.6 : 1), color, opacity: isAiming ? 1 : 0.55)
    }

    /// Points to an aircraft that is not in the middle yet, with the angle that is left.
    private mutating func addArrow(to aircraft: SightedAircraft) {
        var turn = projection.turn(toward: aircraft.direction)
        guard turn.angle > 8 else { return }
        // The shortest way to something behind the user leads over their head, but people turn around.
        let sideways = projection.azimuthOfCenter.map { signedDegrees(aircraft.position.azimuth - $0) } ?? 0
        if abs(sideways) > 50 { turn = (abs(sideways), SIMD2(sideways < 0 ? -1 : 1, 0)) }
        let (center, direction) = (projection.center, turn.direction)
        func point(_ distance: Double, _ side: Double) -> CGPoint {
            CGPoint(
                x: center.x + distance * direction.x - side * direction.y,
                y: center.y + distance * direction.y + side * direction.x
            )
        }
        let start = Self.radius + 26
        drawing.add(
            [.move(point(start, -8)), .line(point(start + 10, 0)), .line(point(start, 8))],
            .line(width: 2),
            .ink
        )
        let label = point(start + 26, 0)
        drawing.write(
            "\(Int(turn.angle.rounded()))°",
            at: CGPoint(x: label.x, y: label.y - 4),
            in: .scope,
            .ink,
            alignment: .center,
            haloWidth: 4
        )
    }
}
