import AVFoundation
import NearbyAircraftPresentation
import OSLog

/// Reads short texts aloud.
@MainActor
final class Voice: NSObject {
    private let synthesizer = AVSpeechSynthesizer()
    private var current: (text: ObjectIdentifier, continuation: CheckedContinuation<Void, Never>)?
    private var voiceIdentifier: String?

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    /// Returns at the end, or when the task is cancelled.
    func speak(_ text: String) async {
        do {
            try await Self.beginAudioSession()
        } catch {
            return Logger.app.notice("The voice cannot be used: \(String(describing: error), privacy: .public)")
        }
        if voiceIdentifier == nil { voiceIdentifier = await Self.preferredVoiceIdentifier() }
        guard current == nil else { return }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voiceIdentifier.flatMap(AVSpeechSynthesisVoice.init(identifier:))
        // A phone call can interrupt the voice without ending it.
        let timeout = Task {
            try? await Task.sleep(for: .seconds(5 + text.count / 8))
            if !Task.isCancelled { stop() }
        }
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                current = (ObjectIdentifier(utterance), continuation)
                synthesizer.speak(utterance)
            }
        } onCancel: {
            Task { @MainActor in stop() }
        }
        timeout.cancel()
        await Self.endAudioSession()
    }

    // These can take a moment, in which the radar would stand still. So they do not run on the main actor.

    /// Returns the voice that iOS uses for English, or a better one if the user has loaded it in the settings of iOS.
    private nonisolated static func preferredVoiceIdentifier() async -> String? {
        let standard = AVSpeechSynthesisVoice(language: "en-US")
        let best = AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language == "en-US" && !$0.voiceTraits.contains(.isNoveltyVoice) }
            .max { $0.quality.rawValue < $1.quality.rawValue }
        // Of several voices with the same quality, `best` can be any.
        guard let best, best.quality.rawValue > standard?.quality.rawValue ?? 0 else { return standard?.identifier }
        return best.identifier
    }

    private nonisolated static func beginAudioSession() async throws {
        // Music becomes quieter for a moment.
        try AVAudioSession.sharedInstance().setCategory(.playback, mode: .voicePrompt, options: .duckOthers)
        try AVAudioSession.sharedInstance().setActive(true)
    }

    private nonisolated static func endAudioSession() async {
        // If that fails, the music becomes louder again when the user closes the app.
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func stop() {
        synthesizer.stopSpeaking(at: .immediate)
        if let current { finish(current.text) }
    }

    private func finish(_ text: ObjectIdentifier) {
        guard let current, current.text == text else { return }
        self.current = nil
        current.continuation.resume()
    }
}

extension Voice: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let text = ObjectIdentifier(utterance)
        Task { @MainActor in finish(text) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        let text = ObjectIdentifier(utterance)
        Task { @MainActor in finish(text) }
    }
}

extension PhoneServices {
    func speak(_ call: TrafficCall, units: UnitSystem) async { await voice.speak(call.text(units)) }
}
