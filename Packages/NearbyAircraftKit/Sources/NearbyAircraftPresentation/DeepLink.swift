import Foundation
import NearbyAircraftCore

/// A place in the app that widgets, notifications and Live Activities open, such as `nearbyaircraft://aircraft/a1b2c3`.
public enum DeepLink: Sendable, Hashable {
    case nearby
    case alerts
    case aircraft(AircraftAddress)

    private static let scheme = "nearbyaircraft"

    public init?(_ url: URL) {
        guard url.scheme == Self.scheme else { return nil }
        let argument = url.pathComponents.dropFirst().first
        switch (url.host(), argument) {
        case ("nearby", nil): self = .nearby
        case ("alerts", nil): self = .alerts
        case ("aircraft", let text?):
            guard let address = AircraftAddress(text) else { return nil }
            self = .aircraft(address)
        default: return nil
        }
    }

    public var url: URL {
        var components = URLComponents()
        components.scheme = Self.scheme
        switch self {
        case .nearby: components.host = "nearby"
        case .alerts: components.host = "alerts"
        case .aircraft(let address): (components.host, components.path) = ("aircraft", "/\(address)")
        }
        guard let url = components.url else { preconditionFailure("The parts of the URL are not valid: \(self)") }
        return url
    }
}
