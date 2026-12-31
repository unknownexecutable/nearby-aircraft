import Foundation
import NearbyAircraftCore
import NearbyAircraftPresentation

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

extension AlertSuggestion {
    var name: LocalizedStringResource {
        switch self {
        case .emergencies: "Emergencies"
        case .military: "Military aircraft"
        case .giants: "Giants"
        case .lowHelicopters: "Low helicopters"
        }
    }
}

extension AlertRule {
    /// Its conditions, such as `Helicopters, up to 1,500 ft, within 3 mi`.
    func summary(_ units: UnitSystem) -> String {
        var parts = AircraftGroup.allCases.filter { filter[includes: $0] }.map { String(localized: $0.name) }
        if filter.isInDistress { parts.append(String(localized: "Emergencies")) }
        parts += filter.typeNames + filter.flightNames + filter.airlineCodes + filter.countryCodes
        let (heights, speeds) = (units.text(length:), units.text(speed:))
        parts += [
            filter.minimumAltitude.map { String(localized: "from \(heights($0))") },
            filter.maximumAltitude.map { String(localized: "up to \(heights($0))") },
            filter.minimumSpeed.map { String(localized: "from \(speeds($0))") },
            filter.maximumSpeed.map { String(localized: "up to \(speeds($0))") },
            maximumDistance.map { String(localized: "within \(units.text(distance: $0))") },
        ].compactMap(\.self)
        return parts.formatted(.list(type: .and, width: .narrow))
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

extension SkyEvent {
    var name: LocalizedStringResource { squawk.flatMap(Rarity.init)?.name ?? kind.name }
}

extension SkyEvent.Kind {
    fileprivate var name: LocalizedStringResource {
        switch self {
        case .distress: "Emergency"
        case .rapidDescent: "Rapid descent"
        case .goAround: "Go-around"
        case .supersonic: "Supersonic flight"
        case .circling: "Circling"
        case .formation: "Formation"
        case .refueling: "Tanker flying laps"
        case .militaryLaps: "Military aircraft flying laps"
        case .holding: "Waiting to land"
        case .interference: "GPS interference"
        }
    }

    var symbolName: String {
        switch self {
        case .distress: "exclamationmark.triangle"
        case .rapidDescent: "arrow.down.right"
        case .goAround: "arrow.uturn.up"
        case .supersonic: "bolt"
        case .circling: "arrow.trianglehead.clockwise"
        case .formation: "square.on.square"
        case .refueling: "fuelpump"
        case .militaryLaps: "repeat"
        case .holding: "hourglass"
        case .interference: "antenna.radiowaves.left.and.right.slash"
        }
    }
}

extension ListeningPlace {
    var name: LocalizedStringResource {
        switch self {
        case .outdoors: "Outdoors"
        case .openWindow: "Indoors, open window"
        case .closedWindow: "Indoors, closed window"
        }
    }
}

extension VisualContact.Obstacle {
    var name: LocalizedStringResource {
        switch self {
        case .horizon: "Too low"
        case .clouds: "Above the clouds"
        case .haze: "Hidden by haze"
        case .distance: "Too far away"
        }
    }
}

extension CelestialBody {
    var name: LocalizedStringResource {
        switch self {
        case .sun: "Sun"
        case .moon: "Moon"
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

extension CardFace.State {
    var name: LocalizedStringResource {
        switch self {
        case .missing: "Not received yet"
        case .onRadar: "Received"
        case .seen: "Seen"
        }
    }
}

extension AircraftType.Scarcity {
    var name: LocalizedStringResource {
        switch self {
        case .common: "Common"
        case .uncommon: "Uncommon"
        case .rare: "Rare"
        case .veryRare: "Very rare"
        }
    }
}

extension SkyRecords.Kind {
    var name: LocalizedStringResource {
        switch self {
        case .rarest: "Rarest"
        case .oldest: "Oldest"
        case .highest: "Highest"
        case .fastest: "Fastest"
        }
    }
}

extension AircraftFamily {
    var name: LocalizedStringResource {
        switch self {
        case .fourEngineAirliners: "Four engines"
        case .widebodies: "Wide body"
        case .narrowbodies: "Airliners"
        case .propellerAirliners: "Propeller airliners"
        case .businessJets: "Business jets"
        case .transports: "Transport"
        case .fighters: "Fighters"
        case .helicopters: "Helicopters"
        case .lightTwins: "Light twins"
        case .lightAircraft: "Light aircraft"
        }
    }
}

extension CollectionSet {
    var name: LocalizedStringResource {
        switch self {
        case .airbus: "Airbus"
        case .boeing: "Boeing"
        case .embraer: "Embraer"
        case .largest: "Largest aircraft"
        case .fourEngines: "Four engines"
        case .reconnaissance: "Reconnaissance"
        case .coldWar: "Cold War"
        case .classicAirliners: "Classic propeller airliners"
        case .warbirds: "Warbirds"
        case .helicopters: "Helicopters"
        case .businessJets: "Business jets"
        }
    }
}

extension DailyTarget {
    func name(_ units: UnitSystem) -> String {
        switch goal {
        case .type(let code): Atlas.bundled.aircraftType(code)?.name ?? code.string
        case .airline(let code): Atlas.bundled.airline(icao: code)?.name ?? code.string
        case .feature(.airliner): String(localized: "An airliner")
        case .feature(.widebody): String(localized: "A wide-body aircraft")
        case .feature(.fourEngines): String(localized: "An aircraft with four engines")
        case .feature(.turboprop): String(localized: "A turboprop airliner")
        case .feature(.businessJet): String(localized: "A business jet")
        case .feature(.helicopter): String(localized: "A helicopter")
        case .feature(.military): String(localized: "A military aircraft")
        case .feature(.highAltitude):
            String(localized: "An aircraft above \(units.text(length: DailyTarget.Feature.minimumHighAltitude))")
        case .newRareType: String(localized: "A rare type that you have not seen yet")
        }
    }

    /// For a small card.
    func shortName(_ units: UnitSystem) -> String {
        switch goal {
        case .type, .airline: name(units)
        case .feature(.airliner): String(localized: "Airliner")
        case .feature(.widebody): String(localized: "Wide body")
        case .feature(.fourEngines): String(localized: "Four engines")
        case .feature(.turboprop): String(localized: "Turboprop")
        case .feature(.businessJet): String(localized: "Business jet")
        case .feature(.helicopter): String(localized: "Helicopter")
        case .feature(.military): String(localized: "Military")
        case .feature(.highAltitude):
            String(localized: "Above \(units.text(length: DailyTarget.Feature.minimumHighAltitude))")
        case .newRareType: String(localized: "New rare type")
        }
    }
}

extension NotificationKind {
    var name: LocalizedStringResource {
        switch self {
        case .alert: "Alerts"
        case .rareType: "Rare types"
        case .followedFlight: "Followed flight"
        case .handoff: "Friends"
        case .spaceStation: "Space Station"
        case .day: "Picture of the day"
        }
    }
}

extension NotificationAction {
    var name: LocalizedStringResource {
        switch self {
        case .lookUp: "Look up"
        case .follow: "Follow"
        }
    }

    var symbolName: String {
        switch self {
        case .lookUp: "viewfinder"
        case .follow: "bell"
        }
    }
}

extension ReceiverStatus {
    var name: LocalizedStringResource {
        switch self {
        case .connecting: "Connecting"
        case .receiving(let aircraftCount): "\(aircraftCount) aircraft"
        case .invalidAddress: "This is not an address"
        case .noList: "The device has no current list of aircraft"
        case .noNetworkAccess: "The app has no access to your network"
        case .insecureAddress: "This address is not in your network and needs https"
        case .unreachable: "Not reachable"
        }
    }
}

extension Contrail {
    var name: LocalizedStringResource {
        switch self {
        case .impossible: "No, the air is too warm"
        case .possible: "Possible in moist air"
        case .certain: "Yes, the air is cold enough"
        }
    }
}

extension RadarSound {
    var name: LocalizedStringResource {
        switch self {
        case .nothing: "Off"
        case .notes: "A note for every aircraft"
        case .voice: "A voice for the closest"
        }
    }

    var symbolName: String {
        switch self {
        case .nothing: "speaker"
        case .notes: "music.note"
        case .voice: "speaker.wave.2.fill"
        }
    }
}
