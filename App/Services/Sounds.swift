import AVFoundation
import NearbyAircraftPresentation
import OSLog

/// Plays the small sounds. Nothing of it happens on the main thread, because it can take a moment to start the audio.
actor Sounds {
    /// How many times the same sound can overlap itself.
    private static let maximumCount = 3

    /// The oldest one of each sound comes first.
    private var players: [SoundEffect: [AVAudioPlayer]] = [:]

    func play(_ sound: SoundEffect, volume: Double) {
        do {
            let session = AVAudioSession.sharedInstance()
            // In the silent mode, there is no sound. The music of other apps goes on.
            if session.category != .ambient { try session.setCategory(.ambient, mode: .default) }
            let player = try player(for: sound)
            player.volume = Float(volume)
            player.currentTime = 0
            player.play()
        } catch {
            Logger.app.notice("A sound cannot be played: \(String(describing: error), privacy: .public)")
        }
    }

    private func player(for sound: SoundEffect) throws -> AVAudioPlayer {
        var players = players[sound] ?? []
        let player: AVAudioPlayer
        if let index = players.firstIndex(where: { !$0.isPlaying }) {
            player = players.remove(at: index)
        } else if players.count < Self.maximumCount {
            player = try AVAudioPlayer(data: sound.file)
        } else {
            player = players.removeFirst()
        }
        self.players[sound] = players + [player]
        return player
    }
}

extension PhoneServices {
    func play(_ sound: SoundEffect, volume: Double) { Task { await sounds.play(sound, volume: volume) } }
}
