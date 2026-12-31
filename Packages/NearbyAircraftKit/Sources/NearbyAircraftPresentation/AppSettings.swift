import Foundation
import NearbyAircraftCore

/// The settings of the user, which the app shares with its widgets.
public struct AppSettings: Sendable, Equatable {
    /// The distances that the user can choose for the surroundings, in nautical miles.
    public static let radii = [5, 10, 25, 50, 100]

    public var units = UnitSystem.aviation
    public var core = CoreSettings()
    public var mapFilter = TrackFilter()
    public var keepsScreenOn = false
    /// Whether to notify the user before a visible pass of the Space Station.
    public var announcesSpaceStation = false
    /// Whether to notify the user of rare types that they have not seen yet, before such an aircraft comes into view.
    public var announcesNewTypes = false
    /// Whether to notify the user in the evening of what the day has brought.
    public var announcesDay = false
    /// Whether to show aircraft that cross the sun. Nobody may look at it, so the user has to have read the warning before.
    public var showsSunCrossings = false
    public var listeningPlace = ListeningPlace.outdoors
    /// Whether the sight shows what the camera sees.
    public var usesCamera = true
    /// The voice and the notes of the radar do not depend on it.
    public var playsSounds = true
    /// Whether the user knows that they can turn the beam.
    var hasTurnedBeam = false
}

extension AppSettings {
    /// Reads what ``DeviceServices`` has stored. If there is nothing, or if it cannot be read, the defaults apply.
    public init(stored data: Data?, logError: (_ message: String) -> Void) {
        self.init()
        guard let data else { return }
        do {
            self = try JSONDecoder().decode(AppSettings.self, from: data)
        } catch {
            logError("The settings cannot be read: \(error)")
        }
    }
}

extension AppSettings: Codable {
    private enum CodingKeys: CodingKey {
        case units, fixedLocation, radius, includesGroundTraffic, recordedHours, mapFilter, keepsScreenOn
        case announcesSpaceStation, announcesNewTypes, announcesDay, showsSunCrossings, listeningPlace
        case receiverAddress, usesCamera, playsSounds, hasTurnedBeam
    }

    /// A value that is missing or that this version of the app does not support keeps its default. The others remain.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func value<Value: Decodable>(_ key: CodingKeys) -> Value? { try? container.decode(Value.self, forKey: key) }
        units = value(.units) ?? units
        core.fixedLocation = value(.fixedLocation)
        core.radius = value(.radius) ?? core.radius
        core.includesGroundTraffic = value(.includesGroundTraffic) ?? core.includesGroundTraffic
        core.recordedHours = value(.recordedHours) ?? core.recordedHours
        core.receiverAddress = value(.receiverAddress) ?? core.receiverAddress
        mapFilter = value(.mapFilter) ?? mapFilter
        keepsScreenOn = value(.keepsScreenOn) ?? keepsScreenOn
        announcesSpaceStation = value(.announcesSpaceStation) ?? announcesSpaceStation
        announcesNewTypes = value(.announcesNewTypes) ?? announcesNewTypes
        announcesDay = value(.announcesDay) ?? announcesDay
        showsSunCrossings = value(.showsSunCrossings) ?? showsSunCrossings
        listeningPlace = value(.listeningPlace) ?? listeningPlace
        usesCamera = value(.usesCamera) ?? usesCamera
        playsSounds = value(.playsSounds) ?? playsSounds
        hasTurnedBeam = value(.hasTurnedBeam) ?? hasTurnedBeam
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(units, forKey: .units)
        try container.encodeIfPresent(core.fixedLocation, forKey: .fixedLocation)
        try container.encode(core.radius, forKey: .radius)
        try container.encode(core.includesGroundTraffic, forKey: .includesGroundTraffic)
        try container.encode(core.recordedHours, forKey: .recordedHours)
        try container.encode(core.receiverAddress, forKey: .receiverAddress)
        try container.encode(mapFilter, forKey: .mapFilter)
        try container.encode(keepsScreenOn, forKey: .keepsScreenOn)
        try container.encode(announcesSpaceStation, forKey: .announcesSpaceStation)
        try container.encode(announcesNewTypes, forKey: .announcesNewTypes)
        try container.encode(announcesDay, forKey: .announcesDay)
        try container.encode(showsSunCrossings, forKey: .showsSunCrossings)
        try container.encode(listeningPlace, forKey: .listeningPlace)
        try container.encode(usesCamera, forKey: .usesCamera)
        try container.encode(playsSounds, forKey: .playsSounds)
        try container.encode(hasTurnedBeam, forKey: .hasTurnedBeam)
    }
}
