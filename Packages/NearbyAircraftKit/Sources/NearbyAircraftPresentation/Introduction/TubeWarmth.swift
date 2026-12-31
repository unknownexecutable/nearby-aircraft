import Foundation
import NearbyAircraftCore

/// The tube of the radar before it is turned on. It becomes warm while the user holds the switch, and cools down when they let go
/// too early.
public struct TubeWarmth: Sendable {
    /// From cold to warm.
    public static let warmUpDuration: Seconds = 1.6
    private static let coolDownDuration: Seconds = 0.8
    /// From the warm tube to the radar on the whole screen.
    public static let openingDuration: Seconds = 1.1

    public private(set) var isHeated = false
    /// When the user has pressed or released the switch, and how warm the tube was then.
    private var change: (date: Date, warmth: Double)?

    public init() {}

    public mutating func setHeated(_ isHeated: Bool, at date: Date) {
        guard isHeated != self.isHeated else { return }
        change = (date, warmth(at: date))
        self.isHeated = isHeated
    }

    /// Returns a number from 0 to 1.
    public func warmth(at date: Date) -> Double {
        guard let change else { return 0 }
        let duration = max(0, date.timeIntervalSince(change.date))
        let difference = isHeated ? duration / Self.warmUpDuration : -duration / Self.coolDownDuration
        return (change.warmth + difference).clamped(to: 0...1)
    }

    /// How much longer the user has to hold the switch.
    public func remainingDuration(at date: Date) -> Seconds { (1 - warmth(at: date)) * Self.warmUpDuration }
}
