import NearbyAircraftCore

/// The heights that a filter lets through, as the user chooses them on a slider.
public struct HeightRange: Sendable, Hashable {
    public enum Limit: Sendable, CaseIterable { case lowest, highest }

    /// `nil` for the ground.
    public private(set) var lowest: Feet?
    /// `nil` without a limit.
    public private(set) var highest: Feet?

    init(lowest: Feet?, highest: Feet?) { (self.lowest, self.highest) = (lowest, highest) }

    /// The colors along the slider.
    public static let colors = LineDrawing.Color.heights(from: 0, to: EveningSky.highestAltitude)

    /// From 0 at the ground to 1 at the height above which few airliners fly.
    public func position(of limit: Limit) -> Double {
        switch limit {
        case .lowest: lowest.map(EveningSky.position(of:)) ?? 0
        case .highest: highest.map(EveningSky.position(of:)) ?? 1
        }
    }

    /// Returns the limit that the user means when they touch the slider somewhere.
    ///
    /// - Parameter isMovingUp: Decides if one of the knobs covers the other one.
    public func limit(closestTo position: Double, isMovingUp: Bool) -> Limit {
        let (lowest, highest) = (self.position(of: .lowest), self.position(of: .highest))
        if highest - lowest < 0.1 { return isMovingUp ? .highest : .lowest }
        return position < (lowest + highest) / 2 ? .lowest : .highest
    }

    /// Moves a limit to the closest round number in the unit of the user, but never past the other one.
    public mutating func move(_ limit: Limit, to position: Double, in units: UnitSystem) {
        let altitude = position.clamped(to: 0...1) * EveningSky.highestAltitude
        set(limit, to: altitude, step: Self.step(at: altitude, in: units))
    }

    /// Moves a limit by round numbers, for those who cannot see the slider.
    public mutating func move(_ limit: Limit, by stepCount: Int, in units: UnitSystem) {
        let altitude = position(of: limit) * EveningSky.highestAltitude
        // Below a limit, the steps can be smaller.
        let step = Self.step(at: altitude + (stepCount < 0 ? -1 : 0), in: units)
        set(limit, to: (altitude + Double(stepCount) * step).clamped(to: 0...EveningSky.highestAltitude), step: step)
    }

    private mutating func set(_ limit: Limit, to altitude: Feet, step: Feet) {
        let altitude = (altitude / step).rounded() * step
        switch limit {
        case .lowest:
            guard altitude < highest ?? .infinity else { return }
            lowest = altitude > 0 ? altitude : nil
        case .highest:
            // At the end of the slider, there is no limit.
            let altitude = altitude > EveningSky.highestAltitude - step / 2 ? nil : max(step, altitude)
            guard altitude ?? .infinity > lowest ?? 0 else { return }
            highest = altitude
        }
    }

    /// Close to the ground, small differences matter.
    private static func step(at altitude: Feet, in units: UnitSystem) -> Feet {
        let isLow = altitude < 10_000
        return units == .metric ? (isLow ? 100 : 500) / 0.3048 : isLow ? 500 : 1000
    }
}

extension TrackFilter {
    public var heights: HeightRange {
        get { HeightRange(lowest: minimumAltitude, highest: maximumAltitude) }
        set { (minimumAltitude, maximumAltitude) = (newValue.lowest, newValue.highest) }
    }
}
