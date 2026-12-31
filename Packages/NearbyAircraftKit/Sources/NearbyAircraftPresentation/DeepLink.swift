import Foundation
import NearbyAircraftCore

/// A place in the app that iOS opens from outside, for example from a widget, a notification or the Action button. As a URL, it is
/// something like `nearbyaircraft://aircraft/a1b2c3`.
public enum DeepLink: Sendable, Hashable {
    case radar
    case nearby
    case alerts
    case dayPicture
    /// What the user has just heard.
    case sounds
    /// The last photos, for example those from the Lock Screen. They can arrive a moment later.
    case photos
    /// The next pass, and its way across the sky.
    case spaceStation
    /// The sky in the direction in which the user holds the device.
    ///
    /// - Parameter aircraft: What the user is looking for, or `nil` for anything.
    case sight(AircraftAddress?)
    case aircraft(AircraftAddress)
    /// The card of an aircraft type.
    case card(ShortCode)

    private static let scheme = "nearbyaircraft"

    public init?(_ url: URL) {
        guard url.scheme == Self.scheme else { return nil }
        let argument = url.pathComponents.dropFirst().first
        switch (url.host(), argument) {
        case ("radar", nil): self = .radar
        case ("nearby", nil): self = .nearby
        case ("alerts", nil): self = .alerts
        case ("day", nil): self = .dayPicture
        case ("sounds", nil): self = .sounds
        case ("photos", nil): self = .photos
        case ("station", nil): self = .spaceStation
        case ("sight", nil): self = .sight(nil)
        case ("sight", let text?):
            guard let address = AircraftAddress(text) else { return nil }
            self = .sight(address)
        case ("aircraft", let text?):
            guard let address = AircraftAddress(text) else { return nil }
            self = .aircraft(address)
        case ("card", let text?):
            guard let type = Atlas.bundled.aircraftType(ShortCode(text)) else { return nil }
            self = .card(type.code)
        default: return nil
        }
    }

    public var url: URL {
        var components = URLComponents()
        components.scheme = Self.scheme
        switch self {
        case .radar: components.host = "radar"
        case .nearby: components.host = "nearby"
        case .alerts: components.host = "alerts"
        case .dayPicture: components.host = "day"
        case .sounds: components.host = "sounds"
        case .photos: components.host = "photos"
        case .spaceStation: components.host = "station"
        case .sight(let address): (components.host, components.path) = ("sight", address.map { "/\($0)" } ?? "")
        case .aircraft(let address): (components.host, components.path) = ("aircraft", "/\(address)")
        case .card(let type): (components.host, components.path) = ("card", "/\(type)")
        }
        guard let url = components.url else { preconditionFailure("The parts of the URL are not valid: \(self)") }
        return url
    }
}
