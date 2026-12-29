import Foundation
import NearbyAircraftCore

// What the values of the engine are called in the app.

/// - Parameter code: The two-letter ISO code.
func countryName(_ code: String) -> String? { Locale.current.localizedString(forRegionCode: code) }

extension AircraftGroup {
    var name: LocalizedStringResource {
        switch self {
        case .airliners: "Airliners"
        case .businessJets: "Business jets"
        case .lightAircraft: "Light aircraft"
        case .helicopters: "Helicopters"
        case .military: "Military aircraft"
        }
    }
}

extension Rarity {
    var name: LocalizedStringResource {
        switch self {
        case .emergency: "Emergency"
        case .hijacking: "Hijacking"
        case .radioFailure: "Radio failure"
        case .military: "Military"
        case .testFlight: "Test flight"
        case .research: "Research"
        case .rareType: "Rare type"
        case .newType: "New type"
        }
    }
}

extension InstrumentReadings.Emergency {
    var name: LocalizedStringResource {
        switch self {
        case .general: "General emergency"
        case .medical: "Medical emergency"
        case .minimumFuel: "Minimum fuel"
        case .radioFailure: "Radio failure"
        case .unlawfulInterference: "Unlawful interference"
        case .downedAircraft: "Downed aircraft"
        }
    }
}

extension InstrumentReadings.AutopilotMode {
    var name: LocalizedStringResource {
        switch self {
        case .autopilot: "Autopilot"
        case .verticalNavigation: "Vertical navigation"
        case .altitudeHold: "Altitude hold"
        case .approach: "Approach"
        case .lateralNavigation: "Lateral navigation"
        case .collisionAvoidance: "Collision avoidance"
        }
    }
}

extension Atlas.Airport.Runway.Surface {
    /// `nil` if it is unknown.
    var name: LocalizedStringResource? {
        switch self {
        case .unknown: nil
        case .paved: "Paved"
        case .unpaved: "Unpaved"
        case .water: "Water"
        }
    }
}
