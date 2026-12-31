import Foundation
import NearbyAircraftCore

/// A short sound of the app. All of them are calculated from tones and noise, so that they fit together.
public enum SoundEffect: Hashable, Sendable {
    /// The beam has met an aircraft, or the user has touched it.
    ///
    /// - Parameter step: From 0 to `highestStep`. The scale has five notes in an octave, which sound good in any order.
    case note(step: Int)
    /// The radar turns on.
    case turnOn
    /// There is an aircraft in the middle of the sight.
    case lock
    /// A card gets its stamp.
    case stamp
    /// An aircraft flies over to a friend.
    case handOff
    /// The picture of the day is complete.
    case complete

    static let highestStep = 14

    /// The higher an aircraft flies, the higher it sounds. On the ground, it has the lowest note.
    static func note(for altitude: Altitude) -> Self {
        .note(step: Int((EveningSky.position(of: altitude.feet ?? 0) * Double(highestStep)).rounded()))
    }

    /// In hertz.
    static func frequency(ofStep step: Int) -> Double {
        let semitones = [0.0, 2, 4, 7, 9][step % 5] + Double(step / 5) * 12
        return 196 * pow(2, semitones / 12)
    }

    // MARK: Parts

    /// It begins abruptly and fades, like something that has been struck.
    private struct Part {
        enum Source {
            case tone
            /// Only the part of it around a frequency.
            case noise
        }

        let source: Source
        let frequencies: (first: Double, last: Double)
        let start: Seconds
        let duration: Seconds
        let volume: Double
        let attack: Seconds
    }

    private static func tone(
        _ frequency: Double,
        to last: Double? = nil,
        at start: Seconds = 0,
        for duration: Seconds,
        _ volume: Double,
        attack: Seconds = 0.003
    ) -> Part {
        Part(
            source: .tone,
            frequencies: (frequency, last ?? frequency),
            start: start,
            duration: duration,
            volume: volume,
            attack: attack
        )
    }

    private static func noise(
        _ frequency: Double,
        to last: Double? = nil,
        at start: Seconds = 0,
        for duration: Seconds,
        _ volume: Double,
        attack: Seconds = 0.002
    ) -> Part {
        Part(
            source: .noise,
            frequencies: (frequency, last ?? frequency),
            start: start,
            duration: duration,
            volume: volume,
            attack: attack
        )
    }

    /// A bell, whose second and fourth overtones are slightly off, as in a real one.
    private static func bell(
        _ frequency: Double,
        at start: Seconds = 0,
        for duration: Seconds,
        _ volume: Double
    ) -> [Part] {
        [
            tone(frequency, at: start, for: duration, volume, attack: 0.004),
            tone(frequency * 2.01, at: start, for: duration * 0.54, volume * 0.35),
            tone(frequency * 3.98, at: start, for: duration * 0.12, volume * 0.22),
        ]
    }

    private var parts: [Part] {
        switch self {
        case .note(let step):
            let frequency = Self.frequency(ofStep: step)
            // It comes back from far away.
            return Self.bell(frequency, for: 1.3, 1) + [
                Self.tone(frequency, at: 0.31, for: 0.9, 0.2, attack: 0.02),
                Self.tone(frequency, at: 0.62, for: 0.8, 0.07, attack: 0.03),
            ]
        case .turnOn:
            // The tube hums while it gets warm. Then the picture is there.
            return [
                Self.tone(98, to: 196, for: 1.2, 0.5, attack: 0.35),
                Self.tone(197, to: 393, for: 1.1, 0.25, attack: 0.4),
                Self.noise(300, to: 2600, for: 0.7, 0.5, attack: 0.3),
            ]
                + [5, 8, 10].enumerated().flatMap { index, step in
                    Self.bell(Self.frequency(ofStep: step), at: 0.6 + Double(index) * 0.07, for: 1.2, 0.5)
                }
        case .lock:
            // The third overtone makes it a little harder than the others.
            return [
                Self.tone(1320, for: 0.07, 1), Self.tone(3960, for: 0.05, 0.11),
                Self.tone(1760, at: 0.085, for: 0.14, 1), Self.tone(5280, at: 0.085, for: 0.1, 0.11),
            ]
        case .stamp:
            // The speaker of an iPhone hardly plays the lowest tone. The one above it makes up for that.
            return [
                Self.tone(110, to: 42, for: 0.28, 1, attack: 0.001),
                Self.tone(230, to: 88, for: 0.2, 0.7, attack: 0.001),
                Self.noise(900, for: 0.07, 1.4), Self.noise(260, for: 0.16, 1.6),
            ]
        case .handOff:
            return [
                Self.noise(300, to: 2200, for: 0.55, 1, attack: 0.3)
            ] + Self.bell(Self.frequency(ofStep: 9), at: 0.5, for: 0.9, 0.35)
        case .complete:
            return [5, 7, 8, 10].enumerated().flatMap { index, step in
                Self.bell(Self.frequency(ofStep: step), at: Double(index) * 0.1, for: 1.2, 0.8)
            }
        }
    }

    /// The highest value, compared with the loudest sound that is possible.
    var loudness: Double {
        switch self {
        // Three of them can sound at the same time.
        case .note: 0.35
        case .turnOn, .handOff: 0.4
        case .lock: 0.25
        case .stamp: 0.8
        case .complete: 0.45
        }
    }

    // MARK: Samples

    /// Per second. The highest frequency is far below half of it.
    static let sampleRate = 22_050

    /// From -1 to 1.
    var samples: [Double] {
        let duration = parts.map { $0.start + $0.duration }.max() ?? 0
        var samples = [Double](repeating: 0, count: Int((duration * Double(Self.sampleRate)).rounded(.up)) + 1)
        for part in parts { Self.add(part, to: &samples) }
        let peak = samples.map(abs).max() ?? 0
        return peak > 0 ? samples.map { $0 / peak * loudness } : samples
    }

    private static func add(_ part: Part, to samples: inout [Double]) {
        let step = 1 / Double(sampleRate)
        let first = Int((part.start / step).rounded())
        let glide = log(part.frequencies.last / part.frequencies.first)
        /// What the volume is at the end, compared with the beginning. Nobody hears that it stops there.
        let rest = log(0.0005)
        var phase = 0.0
        // A filter that lets the noise around the frequency pass.
        var (low, band) = (0.0, 0.0)
        for index in 0..<Int(part.duration / step) where first + index < samples.count {
            let time = Double(index) * step
            let frequency = part.frequencies.first * exp(glide * time / part.duration)
            let volume =
                time < part.attack
                ? time / part.attack : exp(rest * (time - part.attack) / (part.duration - part.attack))
            let value: Double
            switch part.source {
            case .tone:
                value = sin(phase)
                phase += 2 * .pi * frequency * step
            case .noise:
                let coefficient = 2 * sin(.pi * frequency * step)
                let input = RandomSequence.number(for: UInt64(index), 1) * 2 - 1
                low += coefficient * band
                band += coefficient * (input - low - band)
                value = band
            }
            samples[first + index] += value * volume * part.volume
        }
    }

    // MARK: File

    /// The sound as the contents of a WAV file.
    public var file: Data {
        let samples = samples
        let size = UInt32(samples.count * 2)
        var data = Data("RIFF".utf8)
        func append(_ value: some FixedWidthInteger) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        append(36 + size)
        data.append(contentsOf: "WAVEfmt ".utf8)
        // How long the description is.
        append(UInt32(16))
        // Uncompressed, with one channel.
        append(UInt16(1))
        append(UInt16(1))
        append(UInt32(Self.sampleRate))
        // Bytes per second, bytes per sample and bits per sample.
        append(UInt32(Self.sampleRate * 2))
        append(UInt16(2))
        append(UInt16(16))
        data.append(contentsOf: "data".utf8)
        append(size)
        for sample in samples { append(Int16((sample.clamped(to: -1...1) * 32_767).rounded())) }
        return data
    }
}
