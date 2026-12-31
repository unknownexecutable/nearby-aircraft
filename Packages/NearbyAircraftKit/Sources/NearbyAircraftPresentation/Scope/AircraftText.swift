import Foundation
import NearbyAircraftCore

/// What the scope writes about an aircraft, such as `SWA1207`, `B738` and `6,200FT↓ 240KT`.
struct AircraftText {
    let name: String
    let type: String
    let values: String

    init(_ track: Track, _ altitude: Altitude, _ units: UnitSystem) {
        name = track.name
        type = track.type.string
        let arrow = track.verticalRate > 300 ? "↑" : track.verticalRate < -300 ? "↓" : ""
        let altitude = altitude.feet.map { units.scopeText(altitude: $0) + arrow }
        // 0 means that it is unknown.
        let speed = track.groundSpeed > 0 ? units.scopeText(speed: track.groundSpeed) : nil
        values = [altitude, speed].compactMap(\.self).joined(separator: " ")
    }
}

/// Values as controllers see them, in the same way in every language.
extension UnitSystem {
    var distanceSymbol: String {
        switch self {
        case .aviation: "NM"
        case .metric: "KM"
        case .imperial: "MI"
        }
    }

    func scopeText(distance: NauticalMiles) -> String {
        "\(Int(self.distance(distance).value.rounded())) \(distanceSymbol)"
    }

    fileprivate func scopeText(speed: Knots) -> String {
        let symbol =
            switch self {
            case .aviation: "KT"
            case .metric: "KMH"
            case .imperial: "MPH"
            }
        return Self.grouped(Int(self.speed(speed).value.rounded())) + symbol
    }

    /// Altitudes are rounded to hundreds of feet or to tens of meters.
    func scopeText(altitude: Feet) -> String {
        let step = self == .metric ? 10.0 : 100
        let value = (length(altitude).value / step).rounded() * step
        return Self.grouped(Int(value)) + (self == .metric ? "M" : "FT")
    }

    private static func grouped(_ value: Int) -> String {
        let magnitude = String(value.magnitude)
        guard magnitude.count > 3 else { return String(value) }
        return (value < 0 ? "-" : "") + magnitude.dropLast(3) + "," + magnitude.suffix(3)
    }
}
