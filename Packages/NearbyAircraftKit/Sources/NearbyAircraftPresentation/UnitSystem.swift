import Foundation
import NearbyAircraftCore

/// The units in which the app displays the values of the engine.
public enum UnitSystem: String, Sendable, Codable, CaseIterable {
    /// Feet, knots and nautical miles, as pilots and controllers use them.
    case aviation
    case metric
    case imperial

    private static let feetPerMinute = UnitSpeed(symbol: "ft/min", converter: UnitConverterLinear(coefficient: 0.00508))

    /// For altitudes and runways.
    public var lengthUnit: UnitLength { self == .metric ? .meters : .feet }

    public var distanceUnit: UnitLength {
        switch self {
        case .aviation: .nauticalMiles
        case .metric: .kilometers
        case .imperial: .miles
        }
    }

    public var speedUnit: UnitSpeed {
        switch self {
        case .aviation: .knots
        case .metric: .kilometersPerHour
        case .imperial: .milesPerHour
        }
    }

    public func length(_ length: Feet) -> Measurement<UnitLength> {
        Measurement(value: length, unit: .feet).converted(to: lengthUnit)
    }

    public func distance(_ distance: NauticalMiles) -> Measurement<UnitLength> {
        Measurement(value: distance, unit: .nauticalMiles).converted(to: distanceUnit)
    }

    public func speed(_ speed: Knots) -> Measurement<UnitSpeed> {
        Measurement(value: speed, unit: .knots).converted(to: speedUnit)
    }

    public func verticalRate(_ rate: FeetPerMinute) -> Measurement<UnitSpeed> {
        let feetPerMinute = Measurement(value: rate, unit: Self.feetPerMinute)
        return self == .metric ? feetPerMinute.converted(to: .metersPerSecond) : feetPerMinute
    }

    public func temperature(celsius: Double) -> Measurement<UnitTemperature> {
        let temperature = Measurement(value: celsius, unit: UnitTemperature.celsius)
        return self == .imperial ? temperature.converted(to: .fahrenheit) : temperature
    }

    public func pressure(hectopascals: Double) -> Measurement<UnitPressure> {
        let pressure = Measurement(value: hectopascals, unit: UnitPressure.hectopascals)
        return self == .imperial ? pressure.converted(to: .inchesOfMercury) : pressure
    }

    /// Weather reports contain it in statute miles.
    public func visibility(miles: Double) -> Measurement<UnitLength> {
        let visibility = Measurement(value: miles, unit: UnitLength.miles)
        return self == .metric ? visibility.converted(to: .kilometers) : visibility
    }
}

// Numbers of the engine as the user types them, in their own units.

extension Double? {
    public subscript(feetIn units: UnitSystem) -> Double? {
        get { map { units.length($0).value } }
        set { self = newValue.map { Measurement(value: $0, unit: units.lengthUnit).converted(to: .feet).value } }
    }

    public subscript(knotsIn units: UnitSystem) -> Double? {
        get { map { units.speed($0).value } }
        set { self = newValue.map { Measurement(value: $0, unit: units.speedUnit).converted(to: .knots).value } }
    }

    public subscript(nauticalMilesIn units: UnitSystem) -> Double? {
        get { map { units.distance($0).value } }
        set {
            self = newValue.map { Measurement(value: $0, unit: units.distanceUnit).converted(to: .nauticalMiles).value }
        }
    }
}
