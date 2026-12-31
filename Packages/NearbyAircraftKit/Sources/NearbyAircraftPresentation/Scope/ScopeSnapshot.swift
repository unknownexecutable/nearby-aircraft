import Foundation
import NearbyAircraftCore

/// Everything that is needed to draw the scope at a point in time, on any thread.
public struct ScopeSnapshot: Sendable {
    public let background: ScopeBackground
    /// `nil` if there is no traffic yet.
    let scene: SkyScene?
    let time: Timestamp
    let date: Date
    /// The closest aircraft.
    let highlighted: AircraftAddress?
    /// The aircraft that the user is waiting for.
    let awaited: Set<AircraftAddress>

    var units: UnitSystem { background.contents.units }
    public var beam: ScopeBeam { ScopeBeam(direction: ScopeDisplay.beamDirection(at: date)) }
}
