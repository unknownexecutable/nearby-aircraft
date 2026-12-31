import Foundation
import NearbyAircraftCore

/// An airport from above, with the runways in use, the wind, and the aircraft that are about to land. North is up.
public struct AirportPlan: Sendable {
    public static let size = CGSize(width: 360, height: 320)

    /// One of the two directions of a runway.
    private struct Direction {
        /// Such as `28R`.
        let name: String
        let heading: Degrees
        /// Where the runway begins and ends on the screen.
        let start: CGPoint
        let end: CGPoint

        /// Returns a point in front of the runway, on the way of the aircraft that land.
        func point(before distance: Double) -> CGPoint {
            let angle = heading * radiansPerDegree
            return CGPoint(x: start.x - distance * sin(angle), y: start.y + distance * cos(angle))
        }
    }

    private let runways: [(Direction, Direction)]
    /// `false` if the runways are not known.
    public var isEmpty: Bool { runways.isEmpty }

    private static let center = CGPoint(x: size.width / 2, y: size.height / 2)
    private static let roseRadius = 138.0
    /// The size of all runways together. Around them is the space for the approaches.
    private static let innerSize = 124.0
    /// How long before the landing an aircraft appears at the compass.
    private static let approachDuration: Seconds = 330
    private static let font = StrokeFont(height: 7, lineWidth: 1)

    public init(of airport: Atlas.Airport) {
        let prefix = airport.code.string + " "
        let known = Atlas.bundled.runways(around: airport.coordinate, radius: 5).runways.filter {
            $0.name.hasPrefix(prefix)
        }
        let ends = known.map { runway -> (start: LocalPoint, end: LocalPoint) in
            let angle = runway.heading * radiansPerDegree
            func point(_ distance: Double) -> LocalPoint {
                LocalPoint(
                    x: runway.threshold.x + distance * sin(angle),
                    y: runway.threshold.y + distance * cos(angle)
                )
            }
            return (point(-runway.displacement), point(runway.length - runway.displacement))
        }
        let (x, y) = (ends.flatMap { [$0.start.x, $0.end.x] }, ends.flatMap { [$0.start.y, $0.end.y] })
        guard let left = x.min(), let right = x.max(), let bottom = y.min(), let top = y.max() else {
            runways = []
            return
        }
        // A short grass strip must not fill the picture.
        let scale = min(
            Self.innerSize / max(right - left, 0.01),
            Self.innerSize / max(top - bottom, 0.01),
            240
        )
        func position(_ point: LocalPoint) -> CGPoint {
            CGPoint(
                x: Self.center.x + scale * (point.x - (left + right) / 2),
                y: Self.center.y - scale * (point.y - (bottom + top) / 2)
            )
        }
        let directions = zip(known, ends).map { runway, ends in
            Direction(
                name: String(runway.name.dropFirst(prefix.count)),
                heading: runway.heading,
                start: position(ends.start),
                end: position(ends.end)
            )
        }
        // The two directions of a runway follow each other.
        runways = stride(from: 0, to: directions.count - 1, by: 2).map { (directions[$0], directions[$0 + 1]) }
    }

    /// - Parameter windText: Appears in the corner.
    public func drawing(of board: AirportBoard, at time: Timestamp, windText: String? = nil) -> LineDrawing {
        var drawing = LineDrawing()
        addRose(to: &drawing)
        if let weather = board.weather { addWind(from: weather.windDirection, windText, to: &drawing) }
        // The ones in use are on top, where runways cross.
        let sorted = runways.map { (runway: $0, isInUse: isInUse($0, board)) }.sorted { !$0.isInUse && $1.isInUse }
        for (runway, isInUse) in sorted {
            let line = [LineDrawing.Element].line(from: runway.0.start, to: runway.0.end)
            drawing.add(
                line,
                .line(width: 7, isRounded: false),
                isInUse ? .evening(0) : .dimmedInk,
                opacity: isInUse ? 0.95 : 0.45
            )
            drawing.add(line, .dashedLine, .background)
        }
        let directions = runways.flatMap { [$0.0, $0.1] }
        var places = OccupancyGrid(Self.size)
        var arrivals: [(arrival: AirportBoard.Arrival, place: CGPoint)] = []
        for name in board.landingRunways {
            guard let direction = directions.first(where: { $0.name == name }) else { continue }
            let length = distanceToRose(from: direction)
            drawing.add(
                .line(from: direction.point(before: 0), to: direction.point(before: length)),
                .dashedLine,
                .evening(0)
            )
            for arrival in board.arrivals where arrival.runway == name {
                let remainingTime = arrival.time - time
                guard (0...Self.approachDuration).contains(remainingTime) else { continue }
                let place = direction.point(before: length * remainingTime / Self.approachDuration)
                add(arrival, direction.heading, at: place, to: &drawing)
                // The names must not be on top of another aircraft.
                places.occupy(CGRect(x: place.x - 8, y: place.y - 8, width: 16, height: 16))
                arrivals.append((arrival, place))
            }
        }
        for direction in directions { addName(of: direction, to: &drawing, &places) }
        for (arrival, place) in arrivals { addName(of: arrival, at: place, to: &drawing, &places) }
        return drawing
    }

    /// Adds a compass with the numbers of the runways, which are directions in tens of degrees.
    private func addRose(to drawing: inout LineDrawing) {
        drawing.add(.circle(around: Self.center, radius: Self.roseRadius), .line(width: 0.8), .phosphor, opacity: 0.35)
        for number in 1...36 {
            let isNamed = number.isMultiple(of: 3)
            let tick = [LineDrawing.Element].line(
                from: Self.point(toward: Double(number) * 10, Self.roseRadius),
                to: Self.point(toward: Double(number) * 10, Self.roseRadius - (isNamed ? 7 : 4))
            )
            drawing.add(tick, .line(width: 0.8), .phosphor, opacity: isNamed ? 0.7 : 0.35)
            guard isNamed else { continue }
            let place = Self.point(toward: Double(number) * 10, Self.roseRadius + 11)
            drawing.write(
                String(number),
                at: CGPoint(x: place.x, y: place.y - Self.font.height / 2),
                in: Self.font,
                .dimmedInk,
                alignment: .center
            )
        }
    }

    private static func point(toward direction: Degrees, _ distance: Double) -> CGPoint {
        let angle = direction * radiansPerDegree
        return CGPoint(x: center.x + distance * sin(angle), y: center.y - distance * cos(angle))
    }

    private func isInUse(_ runway: (Direction, Direction), _ board: AirportBoard) -> Bool {
        board.landingRunways.contains(runway.0.name) || board.landingRunways.contains(runway.1.name)
    }

    private func addName(of direction: Direction, to drawing: inout LineDrawing, _ places: inout OccupancyGrid) {
        let size = CGSize(width: Self.font.width(of: direction.name), height: Self.font.height)
        // Parallel runways can be so close that their names need different distances.
        for distance in [11.0, 20, 29] {
            let point = direction.point(before: distance)
            let frame = CGRect(
                x: point.x - size.width / 2,
                y: point.y - size.height / 2,
                width: size.width,
                height: size.height
            )
            guard places.isFree(frame) else { continue }
            places.occupy(frame.insetBy(dx: -2, dy: -1))
            drawing.write(direction.name, at: frame.origin, in: Self.font, .ink)
            return
        }
    }

    /// Returns how far it is from the runway to the compass, against the direction of the landing.
    private func distanceToRose(from direction: Direction) -> Double {
        let angle = direction.heading * radiansPerDegree
        let (x, y) = (direction.start.x - Self.center.x, direction.start.y - Self.center.y)
        // Where the line meets the circle
        let along = -x * sin(angle) + y * cos(angle)
        let square = along * along - (x * x + y * y) + Self.roseRadius * Self.roseRadius
        return max(0, square).squareRoot() - along
    }

    private func add(
        _ arrival: AirportBoard.Arrival,
        _ heading: Degrees,
        at place: CGPoint,
        to drawing: inout LineDrawing
    ) {
        var symbol = LineDrawing()
        let color = LineDrawing.Color.height(arrival.track.altitude)
        if let type = Atlas.bundled.aircraftType(arrival.track.type) {
            let elements = Silhouette(of: type).elements(around: .zero, size: 19)
            symbol.add(elements, .line(width: 3), .background)
            symbol.add(elements, .silhouette, color)
        } else {
            symbol.add(.circle(around: .zero, radius: 4), .silhouette, color)
        }
        drawing.add(symbol, rotatedBy: heading, around: place)
    }

    private func addName(
        of arrival: AirportBoard.Arrival,
        at place: CGPoint,
        to drawing: inout LineDrawing,
        _ places: inout OccupancyGrid
    ) {
        let name = arrival.track.name
        let size = CGSize(width: Self.font.width(of: name), height: Self.font.height)
        let origins = [
            CGPoint(x: place.x + 12, y: place.y - size.height / 2),
            CGPoint(x: place.x - 12 - size.width, y: place.y - size.height / 2),
            CGPoint(x: place.x + 6, y: place.y - 12 - size.height),
            CGPoint(x: place.x - 6 - size.width, y: place.y + 12),
        ]
        guard let origin = origins.first(where: { places.isFree(CGRect(origin: $0, size: size)) }) else { return }
        places.occupy(CGRect(origin: origin, size: size).insetBy(dx: -2, dy: -1))
        drawing.write(name, at: origin, in: Self.font, .ink)
    }

    /// Adds an arrow that flies with the wind.
    ///
    /// - Parameter direction: Where the wind comes from, or `nil` if it changes all the time.
    private func addWind(from direction: Degrees?, _ text: String?, to drawing: inout LineDrawing) {
        if let direction {
            var arrow = LineDrawing()
            arrow.add(.line(from: CGPoint(x: 0, y: -14), to: CGPoint(x: 0, y: 14)), .line(width: 2), .flash)
            arrow.add(
                [.move(CGPoint(x: -5, y: 7)), .line(CGPoint(x: 0, y: 14)), .line(CGPoint(x: 5, y: 7))],
                .line(width: 2),
                .flash
            )
            let place = Self.point(toward: direction, Self.roseRadius - 24)
            drawing.add(arrow, rotatedBy: direction, around: place)
        }
        if let text = text.flatMap(StrokeFont.supported) {
            drawing.write(text, at: CGPoint(x: 12, y: 14), in: Self.font, .flash)
        }
    }
}
