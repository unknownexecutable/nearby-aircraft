import Foundation
import NearbyAircraftCapture
import NearbyAircraftCore

/// Why the user does not get a photo that they wanted to take.
public enum PhotoFailure: Sendable {
    case notTaken
    /// There is probably no space left.
    case notStored
    /// The photo library has not accepted it. It stays in the app.
    case notInLibrary
}

/// A photo of the sky, and which aircraft can be on it.
public struct SkyPhoto: Sendable, Identifiable {
    public struct Candidate: Sendable, Identifiable {
        let observation: SkyObservation

        public var id: AircraftAddress { track.address }
        public var track: Track { observation.track }
        public var position: SkyPosition { observation.position }
    }

    /// Why a photo is not in the library of the user.
    public enum LibraryFailure: Sendable {
        case notAllowed
        /// There is probably no space left.
        case failed
    }

    public enum Preview: Sendable, Equatable {
        case notLoaded
        case loading
        /// A JPEG file that is large enough for a card.
        case loaded(Data)
        /// The device cannot read the file of the camera. Maybe there is not enough memory at the moment.
        case unavailable
    }

    public let id: Int
    public let date: Date
    /// `nil` if it is unknown, for example because the photo is from an earlier launch.
    let direction: PhotoDirection?
    /// What was in the middle of the sight.
    let aimedAt: AircraftAddress?
    /// The file of the camera, or `nil` if it is in the photo library of the user.
    var original: PictureName?
    public internal(set) var preview: Preview
    /// `nil` if the photo is in the library, or if the app is still trying.
    public internal(set) var libraryFailure: LibraryFailure?
    /// The most likely one is first. `nil` until the traffic is known.
    public internal(set) var candidates: [Candidate]?
    /// How much of the traffic was known when the app looked for them.
    var coverage: Coverage?
    /// The one on the photo, as soon as that is known.
    public internal(set) var aircraft: Candidate?
    /// What the user has gained with it.
    public internal(set) var sighting: Sighting?
    /// Whether the app is still storing what the user has said about it.
    public internal(set) var isBeingStored = false

    /// Whether the app can find out what is on it.
    public var isDirectionKnown: Bool { direction != nil }
}
