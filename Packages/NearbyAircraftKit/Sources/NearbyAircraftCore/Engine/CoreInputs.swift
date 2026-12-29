public struct CoreSettings: Sendable, Equatable {
    /// The place to observe instead of the location of the user.
    public var fixedLocation: Coordinate?
    /// The radius of the observed area in nautical miles.
    public var radius = 25
    public var includesGroundTraffic = false
    /// How long the traffic is kept for playback. 0 turns the recording off.
    public var recordedHours = 24

    package init() {}
}

/// What the app knows about the location of the user.
public enum UserLocation: Sendable, Equatable {
    /// The device has not determined it yet. After a few seconds, the last known location is used.
    case unknown
    case known(Coordinate)
    /// The user does not allow it. Everything that reveals an earlier location is deleted.
    case denied

    public var coordinate: Coordinate? { if case .known(let coordinate) = self { coordinate } else { nil } }
}

struct CoreInputs: Sendable, Equatable {
    var settings: CoreSettings
    /// The location of the user, even while the engine observes a fixed place.
    var location = UserLocation.unknown {
        didSet { hasUsedLocation = hasUsedLocation || location.coordinate != nil }
    }
    /// Whether a stored response of this process can contain the location of the user.
    private(set) var hasUsedLocation = false

    /// Where the engine observes the sky.
    var observedLocation: Coordinate? { settings.fixedLocation ?? location.coordinate }

    var surroundings: CoverageArea? {
        observedLocation.map { CoverageArea(center: $0, radius: Double(settings.radius)) }
    }

    /// Has to be called when everything that contains the location of the user has been deleted.
    mutating func locationWasDeleted() { hasUsedLocation = location.coordinate != nil }
}
