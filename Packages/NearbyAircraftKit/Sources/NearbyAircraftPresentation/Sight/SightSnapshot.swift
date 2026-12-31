import Foundation
import NearbyAircraftCore

/// Everything that is needed to draw the sight at a point in time, on any thread.
public struct SightSnapshot: Sendable {
    /// Something on the ground that helps the user to find their way.
    struct Landmark: Sendable, Equatable {
        let name: String
        let azimuth: Degrees
    }

    let attitude: DeviceAttitude
    /// See ``SightProjection``.
    let fieldOfView: Degrees
    /// Whether the drawing is on top of the picture of the camera, which can be bright.
    let isOnPicture: Bool
    /// `nil` if there is no traffic yet.
    let scene: SkyScene?
    let time: Timestamp
    let date: Date
    /// The most important ones first.
    let landmarks: [Landmark]
    let units: UnitSystem
    /// The closest aircraft.
    let highlighted: AircraftAddress?
    /// The one in the middle of the sight.
    let aimedAt: AircraftAddress?
    /// Where the user should look.
    let guide: AircraftAddress?
}

/// The words on the screen of the sight, in the language of the user. Its letters are Latin.
public struct SightCaptions: Sendable {
    let sun: String
    /// Below the name of the sun.
    let sunWarning: String
    let moon: String

    public init(sun: String, sunWarning: String, moon: String) {
        self.sun = StrokeFont.supported(sun) ?? ""
        self.sunWarning = StrokeFont.supported(sunWarning) ?? ""
        self.moon = StrokeFont.supported(moon) ?? ""
    }
}
