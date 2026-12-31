import Foundation
import NearbyAircraftCore

/// The beam in the hand of the user. With every turn, the sky is a minute farther in the future.
///
/// When they let go of the beam, it runs back to the present.
struct BeamTurn: Sendable {
    /// What the hand has done until a point in time.
    struct State: Sendable {
        /// Where the beam points.
        let direction: Degrees
        /// How often it has been turned.
        let count: Double
        /// 1 in the hand of the user, and less while the beam runs back.
        let grip: Double

        /// How far the sky is in the future.
        var lead: Seconds { count * BeamTurn.leadPerTurn }
    }

    static let leadPerTurn: Seconds = 60

    /// When the user has taken the beam.
    private let start: Date
    /// Where the beam would be without its turns.
    private let startDirection: Degrees
    private let maximumCount: Double
    private(set) var count: Double
    /// When they have let go of it.
    private var end: Date?

    /// - Parameters:
    ///   - count: How often the beam has been turned already, if it was still running back.
    ///   - direction: Where it was then.
    init(at start: Date, count: Double = 0, direction: Degrees? = nil, maximumLead: Seconds) {
        self.start = start
        maximumCount = max(0, maximumLead) / Self.leadPerTurn
        let count = min(count, maximumCount)
        self.count = count
        startDirection = direction.map { $0 - count * 360 } ?? ScopeDisplay.beamDirection(at: start)
    }

    var isHeld: Bool { end == nil }
    /// When the beam is back in the present. `nil` while the user holds it.
    var returnDate: Date? { end.map { $0 + Self.returnDuration(afterTurns: count) } }
    var isAtEnd: Bool { count >= maximumCount }

    /// - Parameter angle: Clockwise. The past cannot be reached.
    mutating func turn(by angle: Degrees) {
        guard isHeld else { return }
        count = (count + angle / 360).clamped(to: 0...maximumCount)
    }

    mutating func letGo(at end: Date) { if isHeld { self.end = end } }

    /// How long the beam needs to run back.
    static func returnDuration(afterTurns count: Double) -> Seconds { 0.5 + 0.15 * count }

    /// Returns `nil` as soon as the beam is back.
    func state(at date: Date) -> State? {
        let end = end ?? date
        let part = max(0, date.timeIntervalSince(end)) / Self.returnDuration(afterTurns: count)
        guard part < 1 else { return nil }
        let progress = part * part * (3 - 2 * part)
        // The beam of the present has gone on. Whole turns of it do not matter.
        let missedTurns = max(0, end.timeIntervalSince(start)) / ScopeDisplay.turnDuration
        let lateness =
            missedTurns.truncatingRemainder(dividingBy: 1) + date.timeIntervalSince(end) / ScopeDisplay.turnDuration
        let gap = compassDegrees(ScopeDisplay.beamDirection(at: start) - startDirection) / 360
        let turns = (gap + lateness) * progress + count * (1 - progress)
        return State(
            direction: compassDegrees(startDirection + turns * 360),
            count: count * (1 - progress),
            grip: 1 - progress
        )
    }
}

/// The ring around the antenna while the user turns the beam, and how far the sky is ahead.
struct TurnDial {
    private static let radius = 108.0
    private static let font = StrokeFont(height: 22, lineWidth: 2)

    let turn: BeamTurn.State

    func add(around center: CGPoint, to drawing: inout LineDrawing) {
        func point(toward direction: Degrees, _ distance: Double) -> CGPoint {
            let angle = direction * radiansPerDegree
            return CGPoint(x: center.x + distance * sin(angle), y: center.y - distance * cos(angle))
        }
        // One for each second of the minute. Those that the beam has passed in this turn are bright.
        var ticks: (passed: [LineDrawing.Element], others: [LineDrawing.Element]) = ([], [])
        let passedAngle = turn.count.truncatingRemainder(dividingBy: 1) * 360
        for index in 0..<60 {
            let direction = Double(index) * 6
            let length = index.isMultiple(of: 5) ? 9.0 : 5
            let tick = [LineDrawing.Element].line(
                from: point(toward: direction, Self.radius),
                to: point(toward: direction, Self.radius + length)
            )
            if compassDegrees(turn.direction - direction) <= passedAngle {
                ticks.passed += tick
            } else {
                ticks.others += tick
            }
        }
        drawing.add(ticks.others, .line(width: 1), .phosphor, opacity: 0.55 * turn.grip)
        drawing.add(ticks.passed, .line(width: 1.6), .flash, opacity: turn.grip)
        drawing.add(
            .line(
                from: point(toward: turn.direction, Self.radius - 9),
                to: point(toward: turn.direction, Self.radius + 15)
            ),
            .line(width: 3),
            .flash,
            opacity: turn.grip
        )

        let seconds = Int(turn.lead.rounded())
        let text = "+\(seconds / 60):" + (seconds % 60 < 10 ? "0" : "") + String(seconds % 60)
        let area = Self.textArea(around: center)
        drawing.add(.rectangle(area), .area, .background, opacity: 0.75 * turn.grip)
        let place = CGPoint(x: area.midX, y: area.midY - Self.font.height / 2)
        drawing.write(text, at: place, in: Self.font, .flash, opacity: turn.grip, alignment: .center)
    }

    /// Below the antenna. The texts of the aircraft leave it free.
    static func textArea(around center: CGPoint) -> CGRect {
        let size = CGSize(width: font.width(of: "+0:00") + 16, height: font.height + 14)
        return CGRect(x: center.x - size.width / 2, y: center.y + 19, width: size.width, height: size.height)
    }
}
