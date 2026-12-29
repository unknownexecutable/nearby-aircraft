import Foundation
import NearbyAircraftCore

/// The time in a recording while it is played.
public struct PlaybackClock: Sendable {
    public enum Speed: Double, Sendable, CaseIterable, Identifiable {
        case normal = 1
        case x10 = 10
        case x30 = 30
        case x60 = 60

        public var id: Self { self }
    }

    public let period: ClosedRange<Date>
    public private(set) var speed = Speed.x10
    /// When the recording has been at ``startDate``, or `nil` while it is paused.
    private var startTime: Timestamp?
    private var startDate: Date

    init(for period: ClosedRange<Date>) {
        self.period = period
        startDate = period.lowerBound
    }

    public func date(at time: Timestamp) -> Date {
        guard let startTime else { return startDate }
        return min(period.upperBound, startDate + (time - startTime) * speed.rawValue)
    }

    /// Returns how much of the recording has been played, from 0 to 1.
    public func position(at time: Timestamp) -> Double {
        date(at: time).timeIntervalSince(period.lowerBound) / max(1, duration)
    }

    private var duration: Seconds { period.upperBound.timeIntervalSince(period.lowerBound) }

    /// Whether the recording is played. It stops at the end.
    public func isPlaying(at time: Timestamp) -> Bool { startTime != nil && date(at: time) < period.upperBound }

    /// When a date is reached, or `nil` while the recording is paused.
    func time(of date: Date) -> Timestamp? {
        startTime.map { $0 + date.timeIntervalSince(startDate) / speed.rawValue }
    }

    /// Starts again from the beginning at the end of the recording.
    public mutating func play(at time: Timestamp) {
        startDate = date(at: time)
        if startDate >= period.upperBound { startDate = period.lowerBound }
        startTime = time
    }

    public mutating func pause(at time: Timestamp) {
        startDate = date(at: time)
        startTime = nil
    }

    mutating func seek(to date: Date, at time: Timestamp) {
        startDate = min(max(date, period.lowerBound), period.upperBound)
        if startTime != nil { startTime = time }
    }

    /// - Parameter position: From 0 to 1.
    mutating func seek(toPosition position: Double, at time: Timestamp) {
        seek(to: period.lowerBound + position * duration, at: time)
    }

    mutating func setSpeed(_ speed: Speed, at time: Timestamp) {
        seek(to: date(at: time), at: time)
        self.speed = speed
    }
}
