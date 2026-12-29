import NearbyAircraftCore
import NearbyAircraftPresentation
import SwiftUI

/// What the transponder of an aircraft sends.
struct InstrumentSections: View {
    let instruments: InstrumentReadings
    /// Of the flight over the ground.
    let heading: Degrees?
    let units: UnitSystem

    var body: some View {
        if let emergency = instruments.emergency {
            Label(String(localized: emergency.name), systemImage: "exclamationmark.triangle")
        }
        ValueSection("Airspeed", speeds)
        ValueSection("Attitude", attitude)
        ValueSection("Air", air)
        ValueSection("Altitude", altitudes)
        ValueSection("Autopilot", autopilot)
        ValueSection("Signal", signal)
    }

    private var speeds: [ValueRow] {
        [
            ValueRow("Indicated", instruments.indicatedAirspeed.map(units.text(speed:))),
            ValueRow("True", instruments.trueAirspeed.map(units.text(speed:))),
            ValueRow("Mach", instruments.mach?.formatted(.number.precision(.fractionLength(2)))),
        ]
    }

    private var attitude: [ValueRow] {
        let turnRate = instruments.turnRate?.formatted(.number.precision(.fractionLength(1)))
        return [
            ValueRow("True heading", instruments.trueHeading?.headingText),
            ValueRow("Magnetic heading", instruments.magneticHeading?.headingText),
            ValueRow("Bank angle", instruments.rollAngle?.angleText),
            ValueRow("Turn rate per second", turnRate.map { $0 + "°" }),
        ]
    }

    private var air: [ValueRow] {
        let tailwind = instruments.tailwind(on: heading)
        return [
            ValueRow("Wind", instruments.windSpeed.map { units.text(wind: $0, from: instruments.windDirection) }),
            ValueRow(tailwind ?? 0 < 0 ? "Headwind" : "Tailwind", tailwind.map { units.text(speed: abs($0)) }),
            ValueRow("Temperature", instruments.outsideAirTemperature.map(units.text(celsius:))),
        ]
    }

    private var altitudes: [ValueRow] {
        [
            ValueRow("Standard pressure", instruments.pressureAltitude.map(units.text(length:))),
            ValueRow("Satellite navigation", instruments.geometricAltitude.map(units.text(length:))),
            ValueRow("Barometric rate", instruments.barometricRate.map(units.text(verticalRate:))),
            ValueRow("Geometric rate", instruments.geometricRate.map(units.text(verticalRate:))),
            ValueRow("Altimeter setting", instruments.altimeterSetting.map(units.text(hectopascals:))),
        ]
    }

    private var autopilot: [ValueRow] {
        let modes = InstrumentReadings.AutopilotMode.allCases.filter(instruments.autopilotModes.contains)
        return [
            ValueRow("Selected altitude", instruments.selectedAltitude.map(units.text(length:))),
            ValueRow("Planned altitude", instruments.plannedAltitude.map(units.text(length:))),
            ValueRow("Selected heading", instruments.selectedHeading?.headingText),
            ValueRow("Modes", modes.map { String(localized: $0.name) }.formatted(.list(type: .and))),
        ]
    }

    private var signal: [ValueRow] {
        let strength = instruments.signalStrength?.formatted(.number.precision(.fractionLength(1)))
        return [
            ValueRow("Guaranteed accuracy", instruments.containmentRadius.map(units.text(length:))),
            ValueRow("Position accuracy category", instruments.positionAccuracy?.formatted()),
            ValueRow("Source integrity level", instruments.sourceIntegrityLevel?.formatted()),
            ValueRow("ADS-B version", instruments.adsbVersion?.formatted()),
            ValueRow("Signal strength", strength.map { $0 + " dBFS" }),
            ValueRow("Messages", instruments.messageCount?.formatted()),
        ]
    }
}
