import NearbyAircraftCore

/// What the user hears of the radar. It is not a setting, because it should never begin by itself.
public enum RadarSound: CaseIterable, Sendable {
    case nothing
    /// One for each aircraft that the beam meets.
    case notes
    /// It tells what comes closest.
    case voice
}

extension AppModel {
    /// Plays the sound of something that the user has done or found.
    public func play(_ sound: SoundEffect) {
        // It would interrupt the voice, and in a call everybody would hear it.
        guard settings.playsSounds, radarSound != .voice, scopeCall == nil else { return }
        services.play(sound, volume: 1)
    }

    /// Whether the user hears what the beam meets. The first turn after the first launch always sounds.
    private var isBeamAudible: Bool {
        (radarSound == .notes || settings.playsSounds && introduction == .firstTurn)
            && tab == .radar && !isMapShown && page == nil && !isSightShown && scopeCall == nil
    }

    /// Plays a note for each aircraft that the beam meets.
    func playNotes() async {
        var contacts = BeamContacts()
        var pause: Seconds
        repeat {
            pause = 0.5
            guard isBeamAudible, let scene = core.scene.value else {
                contacts = BeamContacts()
                continue
            }
            let beam = scope.beam(at: clock.now)
            let visible = Set(scene.flights.filter { scene.isInView($0, at: beam.time) }.map(\.id))
            let flights = scene.nearbyFlights(at: beam.time).filter {
                $0.distance <= scope.range && visible.contains($0.id)
            }
            let found = contacts.advance(to: beam.direction, flights)
            // More than one at once would only be loud.
            if let closest = found.min(by: { $0.distance < $1.distance }) {
                services.play(.note(for: closest.altitude), volume: 1 - 0.8 * closest.distance / scope.range)
            }
            if scope.isBeamHeld {
                pause = 1 / 30
            } else if let remainingTime = contacts.remainingTime(to: flights) {
                // Slightly later, so that the beam has certainly met it.
                pause = min(pause, remainingTime + 0.01)
            }
        } while (try? await clock.sleep(for: pause)) != nil
    }
}
