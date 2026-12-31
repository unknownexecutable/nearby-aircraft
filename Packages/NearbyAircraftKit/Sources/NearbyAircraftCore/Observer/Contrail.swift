import Foundation

/// The atmosphere to which altimeters are adjusted.
enum StandardAtmosphere {
    /// In kelvins. Above 36,089 feet, it no longer falls.
    static func temperature(at altitude: Feet) -> Double { max(216.65, 288.15 - 0.0019812 * altitude) }

    /// In pascals.
    static func pressure(at altitude: Feet) -> Double {
        guard altitude > 36_089 else { return 101_325 * pow(temperature(at: altitude) / 288.15, 5.25588) }
        return 22_632 * exp(-(altitude - 36_089) / 20_806)
    }
}

/// Whether the exhaust of a jet freezes to a contrail.
public enum Contrail: Sendable {
    case impossible
    /// It depends on the humidity, which no aircraft sends.
    case possible
    case certain

    /// Compares the temperature with the limits after Schmidt and Appleman, for dry and for saturated air.
    ///
    /// - Parameter temperature: In degrees Celsius.
    init(at altitude: Feet, temperature: Double) {
        let limits = Self.limits(at: altitude)
        self = temperature < limits.dry ? .certain : temperature < limits.saturated ? .possible : .impossible
    }

    /// Returns the temperatures below which a contrail forms, in degrees Celsius.
    static func limits(at altitude: Feet) -> (dry: Double, saturated: Double) {
        // While the exhaust mixes with the air, the pressure of its vapor falls by this much per degree. Burning a kilogram of
        // kerosene makes 1.25 kilograms of water and 43.2 megajoules, of which 30 percent move the aircraft.
        let slope = 1.25 * 1004 * StandardAtmosphere.pressure(at: altitude) / (0.622 * 43.2e6 * (1 - 0.3))
        let logarithm = log(slope - 0.053)
        let saturated = -46.46 + 9.43 * logarithm + 0.72 * logarithm * logarithm
        return (saturated - saturationPressure(at: saturated) / slope, saturated)
    }

    /// Of vapor above liquid water, in pascals.
    static func saturationPressure(at temperature: Double) -> Double {
        611.2 * exp(17.62 * temperature / (243.12 + temperature))
    }
}

extension UpperAir {
    /// Below 24,000 feet, the air is only cold enough in the winter of the polar regions.
    public func contrail(at altitude: Feet) -> Contrail {
        guard altitude >= Self.altitudes.lowerBound else { return .impossible }
        return Contrail(at: altitude, temperature: temperature(at: min(altitude, Self.altitudes.upperBound)))
    }
}
