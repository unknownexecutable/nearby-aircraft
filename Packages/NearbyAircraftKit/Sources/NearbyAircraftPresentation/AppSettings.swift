import Foundation
import NearbyAircraftCore

/// The settings of the user, which the app shares with its widgets.
public struct AppSettings: Sendable, Equatable {
    public var units = UnitSystem.aviation
    public var core = CoreSettings()
    public var mapFilter = TrackFilter()
    public var keepsScreenOn = false
    /// Whether to notify the user before a visible pass of the Space Station.
    public var announcesSpaceStation = false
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
        case announcesSpaceStation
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
        mapFilter = value(.mapFilter) ?? mapFilter
        keepsScreenOn = value(.keepsScreenOn) ?? keepsScreenOn
        announcesSpaceStation = value(.announcesSpaceStation) ?? announcesSpaceStation
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(units, forKey: .units)
        try container.encodeIfPresent(core.fixedLocation, forKey: .fixedLocation)
        try container.encode(core.radius, forKey: .radius)
        try container.encode(core.includesGroundTraffic, forKey: .includesGroundTraffic)
        try container.encode(core.recordedHours, forKey: .recordedHours)
        try container.encode(mapFilter, forKey: .mapFilter)
        try container.encode(keepsScreenOn, forKey: .keepsScreenOn)
        try container.encode(announcesSpaceStation, forKey: .announcesSpaceStation)
    }
}
