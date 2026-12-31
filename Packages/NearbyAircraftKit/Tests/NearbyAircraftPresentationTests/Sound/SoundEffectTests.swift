import Foundation
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

@Suite("Sound effect")
struct SoundEffectTests {
    private static let all: [SoundEffect] =
        [.turnOn, .lock, .stamp, .handOff, .complete] + (0...SoundEffect.highestStep).map { .note(step: $0) }

    @Test("begins and ends without a click, and is as loud as it should be", arguments: all)
    func isClean(sound: SoundEffect) throws {
        let samples = sound.samples
        #expect(abs(try #require(samples.first)) < 0.01)
        #expect(abs(try #require(samples.last)) < 0.01)
        #expect(abs(try #require(samples.map(abs).max()) - sound.loudness) < 1e-9)
        #expect(samples.count < 3 * SoundEffect.sampleRate)
    }

    @Test("is higher for an aircraft that is higher")
    func notes() {
        let frequencies = (0...SoundEffect.highestStep).map(SoundEffect.frequency)
        #expect(frequencies == frequencies.sorted())
        #expect(frequencies.first == 196)
        // Five steps are an octave.
        #expect(abs(frequencies[5] - 392) < 1e-9)
        #expect(SoundEffect.note(for: .ground) == .note(step: 0))
        #expect(SoundEffect.note(for: .feet(20_000)) == .note(step: 7))
        #expect(SoundEffect.note(for: .feet(51_000)) == .note(step: SoundEffect.highestStep))
    }

    @Test("has the frequency of its note")
    func frequency() {
        // A tone passes zero twice in each period. The overtones are over after the first part.
        let samples = SoundEffect.note(step: 5).samples[16_000..<18_205]
        let crossings = zip(samples, samples.dropFirst()).count { ($0 < 0) != ($1 < 0) }
        #expect(abs(Double(crossings) / 2 / 0.1 - 392) < 12)
    }

    @Test("is a sound file that every player can read")
    func file() {
        let sound = SoundEffect.lock
        let file = sound.file
        func number(at index: Int, count: Int) -> Int {
            file[index..<index + count].reversed().reduce(0) { $0 << 8 | Int($1) }
        }
        #expect(String(decoding: file[0..<4], as: UTF8.self) == "RIFF")
        #expect(number(at: 4, count: 4) == file.count - 8)
        #expect(String(decoding: file[8..<16], as: UTF8.self) == "WAVEfmt ")
        #expect(number(at: 24, count: 4) == SoundEffect.sampleRate)
        #expect(String(decoding: file[36..<40], as: UTF8.self) == "data")
        #expect(number(at: 40, count: 4) == sound.samples.count * 2)
        #expect(file.count == 44 + sound.samples.count * 2)
    }
}
