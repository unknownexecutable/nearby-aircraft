import Foundation
import NearbyAircraftCore
import Testing

@testable import NearbyAircraftPresentation

@Suite("Playback clock")
struct PlaybackClockTests {
    private let start = Date(timeIntervalSince1970: 1_798_286_400)
    private var clock: PlaybackClock

    init() { clock = PlaybackClock(for: start...(start + 600)) }

    private func time(_ seconds: Seconds) -> Timestamp { Timestamp(seconds: seconds) }

    @Test("advances with its speed and pauses at the end")
    mutating func plays() {
        #expect(!clock.isPlaying(at: time(0)))
        clock.play(at: time(100))
        #expect(clock.date(at: time(110)) == start + 100)
        clock.setSpeed(.x60, at: time(110))
        #expect(clock.date(at: time(111)) == start + 160)
        #expect(clock.isPlaying(at: time(111)))
        #expect(clock.date(at: time(1000)) == start + 600)
        #expect(!clock.isPlaying(at: time(1000)))
    }

    @Test("starts again from the beginning after the end")
    mutating func startsAgain() {
        clock.seek(to: start + 9999, at: time(0))
        #expect(clock.date(at: time(0)) == start + 600)
        clock.play(at: time(5))
        #expect(clock.date(at: time(6)) == start + 10)
    }

    @Test("stands still while it is paused, and continues from a new position")
    mutating func seeks() {
        clock.play(at: time(0))
        clock.pause(at: time(10))
        #expect(clock.date(at: time(50)) == start + 100)
        clock.seek(to: start + 300, at: time(50))
        #expect(clock.date(at: time(60)) == start + 300)
        clock.play(at: time(60))
        clock.seek(to: start - 50, at: time(61))
        #expect(clock.date(at: time(62)) == start + 10)
        clock.seek(toPosition: 0.5, at: time(62))
        #expect(clock.date(at: time(62)) == start + 300)
        #expect(clock.position(at: time(62)) == 0.5)
    }
}
