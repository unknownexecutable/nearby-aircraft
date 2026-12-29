import Foundation

/// The clocks of a device. Tests replace them with simulated ones.
package protocol DeviceClock: Sendable {
    /// The time that the device shows. It jumps when the user changes it.
    var date: Date { get }
    /// The time since an arbitrary point. It never jumps and continues while the device sleeps.
    var uptime: Seconds { get }
    func sleep(for duration: Seconds) async throws
}

package struct SystemClock: DeviceClock {
    private let start = ContinuousClock.now

    package init() {}

    package var date: Date { Date() }
    package var uptime: Seconds { start.duration(to: .now) / .seconds(1) }

    package func sleep(for duration: Seconds) async throws {
        // The tolerance lets the system combine timers, which saves energy.
        try await Task.sleep(for: .seconds(duration), tolerance: .seconds(min(0.05, duration * 0.05)))
    }
}

/// The time of the engine.
///
/// It starts with the time of the device and then follows its uptime. If the user changes the clock, no aircraft moves.
public struct CoreClock: Sendable {
    private let device: any DeviceClock
    private let start: Timestamp
    private let startUptime: Seconds

    init(_ device: any DeviceClock = SystemClock()) {
        self.device = device
        start = Timestamp(seconds: device.date.timeIntervalSince1970)
        startUptime = device.uptime
    }

    public var now: Timestamp { start + (device.uptime - startUptime) }

    /// The time that the device shows.
    public var date: Date { device.date }

    public func date(of timestamp: Timestamp) -> Date { date + (timestamp - now) }

    public func timestamp(of date: Date) -> Timestamp { now + date.timeIntervalSince(self.date) }

    package func sleep(for duration: Seconds) async throws { try await device.sleep(for: max(0, duration)) }
}
