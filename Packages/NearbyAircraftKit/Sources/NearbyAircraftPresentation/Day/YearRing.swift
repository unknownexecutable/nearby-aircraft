import Foundation
import NearbyAircraftCore

/// The year as a ring with a mark for every day, clockwise from January 1 at the top. The days on which the user has seen an
/// aircraft are lit in the colors of their season: blue in winter, golden in summer.
public struct YearRing: Sendable {
    public static let size = CGSize(width: 240, height: 240)

    /// Of this year.
    public let litDayCount: Int
    public let isTodayLit: Bool
    public let drawing: LineDrawing

    init(_ days: Set<LocalDay>, on date: Date, in timeZone: TimeZone, isNorthern: Bool = true) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let today = LocalDay(date, in: timeZone)
        let index = (calendar.ordinality(of: .day, in: .year, for: date) ?? 1) - 1
        let count = calendar.range(of: .day, in: .year, for: date)?.count ?? 365
        let first = today.advanced(by: -index)

        let center = CGPoint(x: Self.size.width / 2, y: Self.size.height / 2)
        func mark(_ day: Int, from inner: Double, to outer: Double) -> [LineDrawing.Element] {
            let angle = 2 * Double.pi * Double(day) / Double(count)
            let (x, y) = (sin(angle), -cos(angle))
            return .line(
                from: CGPoint(x: center.x + inner * x, y: center.y + inner * y),
                to: CGPoint(x: center.x + outer * x, y: center.y + outer * y)
            )
        }
        var (past, future) = ([LineDrawing.Element](), [LineDrawing.Element]())
        var drawing = LineDrawing()
        var litDays: [Int] = []
        for day in 0..<count {
            if days.contains(first.advanced(by: day)) {
                litDays.append(day)
            } else if day <= index {
                past += mark(day, from: 101, to: 108)
            } else {
                future += mark(day, from: 102, to: 106)
            }
        }
        drawing.add(future, .line(width: 0.8), .dimmedInk, opacity: 0.3)
        drawing.add(past, .line(width: 0.8), .dimmedInk, opacity: 0.75)
        for day in litDays {
            // The shortest day is ten days before the end of the year.
            let winter = 0.5 + 0.5 * cos(2 * .pi * Double(day + 10) / Double(count))
            let color = LineDrawing.Color.evening(0.03 + 0.94 * (isNorthern ? winter : 1 - winter))
            drawing.add(mark(day, from: 97, to: 112), .line(width: 3.4), color, opacity: 0.2)
            drawing.add(mark(day, from: 98, to: 111), .line(width: 1.5), color)
        }
        drawing.add(mark(index, from: 114, to: 119), .line(width: 1.8), .flash)
        self.drawing = drawing
        litDayCount = litDays.count
        isTodayLit = days.contains(today)
    }
}
