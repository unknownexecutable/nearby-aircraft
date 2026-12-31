import Foundation
import NearbyAircraftCore

/// The colors of the sky while the sun is at a certain height.
public struct SkyLight: Sendable {
    /// Red, green and blue in sRGB.
    public let zenith: SIMD3<Double>
    /// In between, the blue of the night and the light of the sun meet.
    public let middle: SIMD3<Double>
    public let horizon: SIMD3<Double>
    /// From 0 by day to 1 at night.
    public let starOpacity: Double

    private typealias Color = SIMD3<Double>

    /// Darker than the real sky, so that white text is easy to read in front of it.
    private static let steps: [(elevation: Degrees, zenith: Color, middle: Color, horizon: Color)] = [
        (-18, SIMD3(0.012, 0.018, 0.060), SIMD3(0.018, 0.028, 0.085), SIMD3(0.028, 0.040, 0.098)),
        (-11, SIMD3(0.018, 0.040, 0.130), SIMD3(0.080, 0.070, 0.190), SIMD3(0.260, 0.140, 0.190)),
        (-5, SIMD3(0.035, 0.100, 0.290), SIMD3(0.330, 0.180, 0.350), SIMD3(0.860, 0.400, 0.180)),
        (1, SIMD3(0.050, 0.190, 0.450), SIMD3(0.380, 0.330, 0.460), SIMD3(0.880, 0.560, 0.280)),
        (10, SIMD3(0.040, 0.240, 0.560), SIMD3(0.150, 0.420, 0.660), SIMD3(0.480, 0.620, 0.680)),
        (28, SIMD3(0.030, 0.240, 0.600), SIMD3(0.100, 0.400, 0.720), SIMD3(0.260, 0.560, 0.780)),
    ]

    init(sunElevation: Degrees) {
        let index = Self.steps.lastIndex { $0.elevation <= sunElevation } ?? 0
        let (lower, upper) = (Self.steps[index], Self.steps[min(index + 1, Self.steps.count - 1)])
        let distance = max(1, upper.elevation - lower.elevation)
        let part = ((sunElevation - lower.elevation) / distance).clamped(to: 0...1)
        zenith = lower.zenith + (upper.zenith - lower.zenith) * part
        middle = lower.middle + (upper.middle - lower.middle) * part
        horizon = lower.horizon + (upper.horizon - lower.horizon) * part
        // The brightest stars appear when the sun is six degrees below the horizon, and the faintest ones at 18.
        starOpacity = ((-6 - sunElevation) / 12).clamped(to: 0...1)
    }
}

/// The light of a day, from midnight to midnight.
public struct DayLight: Sendable {
    /// `nil` where the sun does not rise or set on that day.
    public let sunrise: Date?
    public let sunset: Date?
    /// The colors at the horizon, with the same time between them.
    public let colors: [SIMD3<Double>]
    private let interval: DateInterval
    private let location: Coordinate

    /// The air bends the light, and the upper edge of the sun counts.
    private static let elevationAtSunrise: Degrees = -0.833
    private static let sampleCount = 97

    init(on date: Date, at location: Coordinate, in timeZone: TimeZone) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let start = calendar.startOfDay(for: date)
        let interval = DateInterval(
            start: start,
            end: calendar.date(byAdding: .day, value: 1, to: start) ?? start + 86_400
        )
        (self.interval, self.location) = (interval, location)

        func height(at date: Date) -> Double {
            CelestialBody.sun.position(from: location, at: date).elevation - Self.elevationAtSunrise
        }
        let dates = (0..<Self.sampleCount).map { index in
            start + interval.duration * Double(index) / Double(Self.sampleCount - 1)
        }
        let heights = dates.map(height)
        colors = heights.map { SkyLight(sunElevation: $0 + Self.elevationAtSunrise).horizon }

        /// Returns when the sun crosses the horizon.
        func crossing(isRising: Bool) -> Date? {
            for (index, (before, after)) in zip(heights, heights.dropFirst()).enumerated()
            where (before < 0) == isRising && (after < 0) != isRising {
                var (early, late) = (dates[index], dates[index + 1])
                // After ten halves, less than a second is left.
                for _ in 0..<10 {
                    let middle = early + late.timeIntervalSince(early) / 2
                    if (height(at: middle) < 0) == isRising { early = middle } else { late = middle }
                }
                return late
            }
            return nil
        }
        sunrise = crossing(isRising: true)
        sunset = crossing(isRising: false)
    }

    /// Returns which part of the day is over, from 0 to 1.
    public func part(of date: Date) -> Double {
        (date.timeIntervalSince(interval.start) / interval.duration).clamped(to: 0...1)
    }

    /// - Parameter part: Of the day, from 0 to 1.
    public func date(at part: Double) -> Date { interval.start + part.clamped(to: 0...1) * interval.duration }

    /// Returns the colors at the horizon during a part of the day, with the same time between them.
    public func colors(from start: Date, to end: Date) -> [SIMD3<Double>] {
        let (first, last) = (part(of: start), part(of: end))
        return (0...8).map { index in
            let position = (first + (last - first) * Double(index) / 8) * Double(colors.count - 1)
            let (before, after) = (Int(position.rounded(.down)), Int(position.rounded(.up)))
            return colors[before] + (colors[after] - colors[before]) * (position - Double(before))
        }
    }

    public func sunElevation(at date: Date) -> Degrees {
        CelestialBody.sun.position(from: location, at: date).elevation
    }

    public func light(at date: Date) -> SkyLight { SkyLight(sunElevation: sunElevation(at: date)) }
}

extension AppModel {
    /// The light of the day where the user is, or `nil` while that is not known.
    public func dayLight(on date: Date) -> DayLight? {
        core.observedLocation.map { DayLight(on: date, at: $0, in: core.environment.timeZone) }
    }
}
