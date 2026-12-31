import CoreHaptics
import NearbyAircraftPresentation
import OSLog
import SwiftUI

/// Plays what the user feels. Nothing of it happens on the main thread, because it can take a moment to start the engine.
actor Haptics {
    private static let shared = Haptics()

    private var engine: CHHapticEngine?
    private var player: (any CHHapticPatternPlayer)?

    /// Ends the last pattern and begins this one.
    nonisolated static func play(_ pattern: HapticPattern) { Task { await shared.play(pattern) } }

    nonisolated static func stop() { Task { await shared.stop() } }

    private func play(_ pattern: HapticPattern) {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        do {
            let engine = try engine ?? makeEngine()
            self.engine = engine
            // iOS stops it while the app is in the background, and it stops by itself when there is nothing to play.
            try engine.start()
            stop()
            player = try engine.makePlayer(with: CHHapticPattern(pattern))
            try player?.start(atTime: CHHapticTimeImmediate)
        } catch {
            Logger.app.error("A haptic pattern cannot be played: \(String(describing: error), privacy: .public)")
            // The next one gets a new engine.
            engine = nil
        }
    }

    private func makeEngine() throws -> CHHapticEngine {
        let engine = try CHHapticEngine()
        engine.playsHapticsOnly = true
        engine.isAutoShutdownEnabled = true
        return engine
    }

    private func stop() {
        // It fails if the pattern is already over.
        try? player?.stop(atTime: CHHapticTimeImmediate)
        player = nil
    }
}

extension CHHapticPattern {
    fileprivate convenience init(_ pattern: HapticPattern) throws {
        let events = pattern.events.map { event in
            let parameters = [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: Float(event.intensity)),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: Float(event.sharpness)),
            ]
            return if let duration = event.duration {
                CHHapticEvent(
                    eventType: .hapticContinuous,
                    parameters: parameters,
                    relativeTime: event.time,
                    duration: duration
                )
            } else {
                CHHapticEvent(eventType: .hapticTransient, parameters: parameters, relativeTime: event.time)
            }
        }
        let points = pattern.envelope.map {
            CHHapticParameterCurve.ControlPoint(relativeTime: $0.time, value: Float($0.factor))
        }
        let curve = CHHapticParameterCurve(parameterID: .hapticIntensityControl, controlPoints: points, relativeTime: 0)
        try self.init(events: events, parameterCurves: points.isEmpty ? [] : [curve])
    }
}

extension View {
    /// Plays a pattern whenever a value changes to one that is not `nil`.
    func haptic(_ pattern: HapticPattern, trigger: (some Equatable)?) -> some View {
        onChange(of: trigger) { if trigger != nil { Haptics.play(pattern) } }
    }
}
