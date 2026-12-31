import Foundation
import NearbyAircraftCore

extension AppModel {
    /// What leads the user from the first launch to their first aircraft.
    public enum Introduction: Sendable, Hashable, CaseIterable {
        /// The beam turns for the first time, and the aircraft appear.
        case firstTurn
        /// The ``introducedAircraft``, and the way to find it in the sky.
        case firstAircraft
        /// The first day on which the user has seen an aircraft.
        case firstDay
        /// An aircraft of a new type that will come into view.
        case nextAircraft
    }

    /// Goes on by itself when the beam has met everything, and when there is nothing left to show.
    func introduce() async {
        while let step = introduction {
            switch step {
            case .firstTurn: observeFirstTurn()
            case .firstAircraft:
                chooseIntroducedAircraft()
                // The last one has flown away before the user has found it.
                if introducedAircraft == nil, page == nil, !isSightShown { continueIntroduction() }
            case .nextAircraft: if nextNewType == nil { introduction = nil }
            case .firstDay: break
            }
            guard (try? await clock.sleep(for: 0.5)) != nil else { return }
        }
    }

    private func observeFirstTurn() {
        switch surroundings {
        case .loading: break
        // The radar says what is missing.
        case .locationDenied, .noConnection: introduction = nil
        case .scene:
            let start = firstTurnStart ?? clock.now
            firstTurnStart = start
            guard clock.now - start > ScopeDisplay.turnDuration + 1 else { return }
            chooseIntroducedAircraft()
            introduction = .firstAircraft
            if introducedAircraft == nil { continueIntroduction() }
        }
    }

    /// The closest aircraft can be behind the houses. This is the closest one of those that the user can see, until it is out of view.
    private func chooseIntroducedAircraft() {
        let time = clock.now
        if let introducedAircraft, isInView(introducedAircraft, at: time) { return }
        introducedAircraft = ownScene?.nearbyFlights(at: time).first { isInView($0.id, at: time) }?.id
    }

    /// The number of aircraft that the beam has met since the radar was turned on, or `nil` while it is not known what is there.
    public func foundAircraftCount(at time: Timestamp) -> Int? {
        guard let firstTurnStart, let scene = ownScene else { return nil }
        let start = ScopeDisplay.beamDirection(at: clock.date(of: firstTurnStart))
        let turned = (time - firstTurnStart) / ScopeDisplay.turnDuration * 360
        return scene.nearbyFlights(at: time).count { flight in
            let angle = (flight.skyPosition.azimuth - start).truncatingRemainder(dividingBy: 360)
            return (angle < 0 ? angle + 360 : angle) <= turned
        }
    }

    /// Whether nothing flies around the user, for example at night.
    public func isSkyEmpty(at time: Timestamp) -> Bool { ownScene?.nearbyFlights(at: time).isEmpty ?? false }

    /// The next aircraft of a type that the user has not seen. There is still enough time for a notification.
    public var nextNewType: UpcomingView? { expectedNewTypes(after: clock.now + 120).first }

    /// Goes on to the next step, or ends the introduction.
    public func continueIntroduction() {
        switch introduction {
        case .firstAircraft, .firstDay: introduction = nextNewType == nil ? nil : .nextAircraft
        case .firstTurn, .nextAircraft, nil: introduction = nil
        }
    }

    /// Tells the user before an aircraft comes into view, for which iOS asks for the permission.
    public func remind(of aircraft: AircraftAddress) async {
        introduction = nil
        await follow(aircraft)
    }
}
