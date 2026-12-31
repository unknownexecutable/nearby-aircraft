import Foundation
import NearbyAircraftCore

/// What the user feels when something happens, independent of the framework that plays it.
public struct HapticPattern: Sendable {
    public struct Event: Sendable, Hashable {
        /// Since the beginning of the pattern.
        public let time: Seconds
        /// `nil` for a single tap.
        public let duration: Seconds?
        /// From 0 to 1.
        public let intensity: Double
        /// From 0, which feels round, to 1, which feels like a click.
        public let sharpness: Double
    }

    public let events: [Event]
    /// By how much the intensity is multiplied over time.
    public let envelope: [(time: Seconds, factor: Double)]

    /// The end of the last event.
    var duration: Seconds { events.map { $0.time + ($0.duration ?? 0) }.max() ?? 0 }

    private init(_ events: [Event], envelope: [(time: Seconds, factor: Double)] = []) {
        self.events = events
        self.envelope = envelope
    }

    private static func tap(at time: Seconds = 0, _ intensity: Double, _ sharpness: Double) -> Event {
        Event(time: time, duration: nil, intensity: intensity, sharpness: sharpness)
    }

    private static func hum(
        from time: Seconds,
        for duration: Seconds,
        _ intensity: Double,
        _ sharpness: Double
    ) -> Event {
        Event(time: time, duration: duration, intensity: intensity, sharpness: sharpness)
    }
}

extension HapticPattern {
    /// The transformer hums while the tube becomes warm, and the relays click faster and faster.
    ///
    /// - Parameter warmth: That of the tube at the beginning.
    public static func warmUp(from warmth: Double) -> Self {
        let duration = (1 - warmth) * TubeWarmth.warmUpDuration
        let clicks = [0.18, 0.42, 0.61, 0.75, 0.85, 0.92, 0.97].filter { $0 > warmth }.map { part in
            tap(at: (part - warmth) * TubeWarmth.warmUpDuration, 0.25 + 0.5 * part, 0.7)
        }
        return Self(
            [hum(from: 0, for: duration, 0.75, 0.1)] + clicks,
            envelope: [(0, 0.15 + 0.85 * warmth * warmth), (duration / 2, 0.45), (duration, 1)]
        )
    }

    /// The tube flashes.
    public static let turnOn = Self(
        [tap(1, 0.55), hum(from: 0.02, for: 0.9, 0.7, 0.05), tap(at: 0.12, 0.5, 0.2)],
        envelope: [(0, 1), (0.25, 0.4), (0.92, 0)]
    )
    /// The beam meets the closest aircraft.
    public static let echo = Self([tap(0.45, 0.35)])
    /// The sight holds an aircraft.
    public static let lock = Self([tap(0.55, 0.9), tap(at: 0.075, 0.9, 1)])
    /// A stamp comes down on a card, and the card settles.
    public static let stamp = Self([tap(1, 0.25), hum(from: 0, for: 0.06, 0.9, 0), tap(at: 0.13, 0.3, 0.1)])
    /// An aircraft flies away from the finger, and arrives after half a second.
    public static let handOff = Self(
        [tap(0.5, 0.5), hum(from: 0.02, for: 0.46, 0.7, 0.35), tap(at: 0.52, 1, 0.4), tap(at: 0.62, 0.5, 0.8)],
        envelope: [(0, 1), (0.42, 0.15), (0.5, 0.15), (0.51, 1)]
    )
    /// A mark in the ring of the year lights up.
    public static let mark = Self([tap(0.35, 0.8), tap(at: 0.09, 0.5, 0.9), tap(at: 0.2, 0.8, 1)])

    /// The beam runs back to the present, like the dial of an old telephone.
    public static func runBack(afterTurns count: Double) -> Self {
        let duration = BeamTurn.returnDuration(afterTurns: count)
        let tickCount = Int((6 * count).clamped(to: 1...16))
        let ticks = (1...tickCount).map { index in
            // The beam gets faster and then slower.
            let part = 0.5 - sin(asin(1 - 2 * Double(index) / Double(tickCount + 1)) / 3)
            return tap(at: part * duration, 0.35, 0.7)
        }
        return Self(ticks + [tap(at: duration, 0.75, 0.5)])
    }
}
