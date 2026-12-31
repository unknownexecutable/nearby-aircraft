import NearbyAircraftCore
import Testing

@testable import NearbyAircraftPresentation

@Suite("Haptic patterns")
struct HapticPatternTests {
    private static let patterns: [HapticPattern] = [
        .warmUp(from: 0), .warmUp(from: 0.6), .warmUp(from: 0.99), .turnOn, .echo, .lock, .stamp, .mark,
    ]

    @Test("only have values that the phone can play")
    func staysInRange() {
        for pattern in Self.patterns {
            #expect(!pattern.events.isEmpty)
            #expect(pattern.events.allSatisfy { (0...1).contains($0.intensity) && (0...1).contains($0.sharpness) })
            #expect(pattern.events.allSatisfy { $0.time >= 0 && ($0.duration ?? 0.01) > 0 })
            #expect(pattern.envelope.allSatisfy { (0...1).contains($0.factor) })
            #expect(pattern.envelope.map(\.time) == pattern.envelope.map(\.time).sorted())
        }
    }

    @Test("last as long as the tube needs to become warm", arguments: [0, 0.3, 0.6])
    func followsWarmth(warmth: Double) {
        let duration = (1 - warmth) * TubeWarmth.warmUpDuration
        #expect(abs(HapticPattern.warmUp(from: warmth).duration - duration) < 1e-9)
    }

    @Test("are short when they answer something that the user does")
    func areShort() {
        for pattern in [HapticPattern.echo, .lock, .stamp, .mark] { #expect(pattern.duration < 0.3) }
    }
}
