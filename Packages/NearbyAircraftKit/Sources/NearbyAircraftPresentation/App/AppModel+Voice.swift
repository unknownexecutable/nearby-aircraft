import NearbyAircraftCore

extension AppModel {
    /// Between two calls, so that nobody has to listen all the time.
    private static let minimumPause: Seconds = 10
    /// An aircraft that circles comes closest again and again.
    private static let repetitionInterval: Seconds = 600

    /// Tells the user about each aircraft that comes closest, so that they do not have to look at the screen.
    func speakTraffic() async {
        var calls: [AircraftAddress: Timestamp] = [:]
        var isActive = false
        repeat {
            if (radarSound == .voice) != isActive {
                isActive.toggle()
                if isActive {
                    services.startMotionUpdates(for: .voice)
                } else {
                    services.stopMotionUpdates(for: .voice)
                }
            }
            let now = clock.now
            calls = calls.filter { now - $0.value < Self.repetitionInterval }
            guard isActive, let closestAircraft, calls[closestAircraft] == nil,
                // The other people in a call want to talk as well.
                scopeCall == nil, isInView(closestAircraft, at: now),
                let flight = ownScene?.nearbyFlight(closestAircraft, at: now),
                // Those who only listen do not see that the reception is old.
                flight.track.isCurrent(at: now)
            else { continue }
            calls[closestAircraft] = now
            await services.speak(TrafficCall(for: flight, facing: sight.facing), units: settings.units)
            try? await clock.sleep(for: Self.minimumPause)
        } while (try? await clock.sleep(for: 1)) != nil
        if isActive { services.stopMotionUpdates(for: .voice) }
    }
}
