import Foundation
import NearbyAircraftCore

/// The colors of the sky while the sun is at a certain height.
public struct SkyLight: Sendable {
    /// Red, green and blue in sRGB.
    public let zenith: SIMD3<Double>
    public let horizon: SIMD3<Double>
    /// From 0 by day to 1 at night.
    public let starOpacity: Double

    /// Darker than the real sky, so that white text is easy to read in front of it.
    private static let steps: [(elevation: Degrees, zenith: SIMD3<Double>, horizon: SIMD3<Double>)] = [
        (-18, SIMD3(0.009, 0.013, 0.042), SIMD3(0.026, 0.034, 0.088)),
        (-11, SIMD3(0.016, 0.032, 0.10), SIMD3(0.20, 0.125, 0.16)),
        (-5, SIMD3(0.04, 0.09, 0.24), SIMD3(0.80, 0.40, 0.19)),
        (1, SIMD3(0.07, 0.17, 0.37), SIMD3(0.84, 0.57, 0.31)),
        (10, SIMD3(0.07, 0.21, 0.44), SIMD3(0.44, 0.52, 0.57)),
        (28, SIMD3(0.07, 0.22, 0.47), SIMD3(0.30, 0.47, 0.62)),
    ]

    init(sunElevation: Degrees) {
        let index = Self.steps.lastIndex { $0.elevation <= sunElevation } ?? 0
        let (lower, upper) = (Self.steps[index], Self.steps[min(index + 1, Self.steps.count - 1)])
        let distance = max(1, upper.elevation - lower.elevation)
        let part = ((sunElevation - lower.elevation) / distance).clamped(to: 0...1)
        zenith = lower.zenith + (upper.zenith - lower.zenith) * part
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
