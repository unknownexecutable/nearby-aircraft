import Foundation
import NearbyAircraftCore

/// The points of somebody as a way to the right. The rarest type that they have found this week flies it for them.
public struct RaceLine: Sendable {
    public static let size = CGSize(width: 220, height: 20)
    private static let start = 10.0

    public let drawing: LineDrawing

    public init(of standing: FriendsModel.Standing) {
        var drawing = LineDrawing()
        let (middle, end) = (Self.size.height / 2, Self.position(of: standing.share))
        let color: LineDrawing.Color = standing.isUser ? .flash : .phosphor
        for x in stride(from: Self.start, through: Self.size.width - Self.start, by: 8) {
            drawing.add(.circle(around: CGPoint(x: x, y: middle), radius: 0.6), .area, .phosphor, opacity: 0.35)
        }
        // Two trails, which fade with time.
        let (count, length) = (12, end - Self.start)
        for index in 0..<count where length > 1 {
            let (from, to) = (Double(index) / Double(count), Double(index + 1) / Double(count))
            for offset in [-2.2, 2.2] {
                drawing.add(
                    .line(
                        from: CGPoint(x: Self.start + from * length, y: middle + offset),
                        to: CGPoint(x: Self.start + to * length, y: middle + offset)
                    ),
                    // With round ends, the parts would overlap in bright dots.
                    .line(width: 1.2, isRounded: false),
                    color,
                    opacity: 0.7 * to * to
                )
            }
        }
        drawing.addAircraft(standing.bestFind, heading: 90, at: CGPoint(x: end, y: middle), size: 19, in: color)
        self.drawing = drawing
    }

    static func position(of share: Double) -> Double { start + (size.width - 2 * start) * share.clamped(to: 0...1) }
}
