/// The kind of an aircraft. It tells roughly how the aircraft turns, climbs and lands.
///
/// `Tools/atlas/aircraft_types.py` assigns the types to the airframes by these names.
package enum Airframe: String, Sendable, CaseIterable {
    case helicopter
    case propellerTransport  // C-130, DC-6
    case jetTransport  // C-17, BAe 146
    case fourEngineAirliner  // Boeing 747, Airbus A380
    case widebody  // Boeing 777, Airbus A350
    case narrowbody  // Boeing 737, CRJ
    case businessJet
    case propellerAirliner  // ATR 72, DC-3
    case lightTwin
    case fighter
    case longWing  // U-2
    case lightSingle  // Cessna 172

    /// Chooses an airframe by the ICAO type code, the ADS-B emitter category or the altitude, whichever is known first.
    init(type: ShortCode, category: ShortCode, altitude: Altitude) {
        self =
            Atlas.bundled.aircraftTypes[type]?.airframe ?? Self.byCategory[category]
            // Above 18,000 feet, almost everything is an airliner.
            ?? (altitude.feet ?? 0 > 18_000 ? .narrowbody : .lightSingle)
    }

    private static let byCategory: [ShortCode: Airframe] = [
        "A1": .lightSingle, "A2": .businessJet, "A3": .narrowbody, "A4": .narrowbody, "A5": .widebody,
        "A6": .fighter, "A7": .helicopter,
        // Gliders, balloons, parachutists, ultralights and drones.
        "B1": .lightSingle, "B2": .lightSingle, "B3": .lightSingle, "B4": .lightSingle, "B6": .lightSingle,
    ]

    package var isJet: Bool {
        switch self {
        case .narrowbody, .widebody, .fourEngineAirliner, .jetTransport, .businessJet, .fighter: true
        default: false
        }
    }

    /// Whether such aircraft carry passengers or freight for an airline.
    var isAirliner: Bool {
        switch self {
        case .narrowbody, .widebody, .fourEngineAirliner, .propellerAirliner: true
        default: false
        }
    }

    /// Of a common type, or the diameter of the rotor.
    package var wingspan: Feet {
        switch self {
        case .helicopter, .lightSingle: 36
        case .fighter: 35
        case .lightTwin: 45
        case .businessJet: 65
        case .propellerAirliner: 90
        case .longWing: 105
        case .narrowbody: 117
        case .propellerTransport: 132
        case .jetTransport: 170
        case .widebody: 200
        case .fourEngineAirliner: 215
        }
    }

    // The following values come from 3,000 recorded landings. For the few types that were not among them, such as the C-130,
    // they are estimates.

    /// The speed over the ground down to which an aircraft slows for its landing, or `nil` for helicopters, which need no
    /// runway.
    var approachSpeed: Knots? {
        switch self {
        case .helicopter: nil
        case .propellerTransport, .businessJet: 115
        case .jetTransport: 125
        case .fourEngineAirliner, .widebody: 135
        case .narrowbody: 130
        case .propellerAirliner: 100
        case .lightTwin: 110
        case .fighter: 140
        case .longWing: 80
        case .lightSingle: 90
        }
    }

    var minimumRunwayLength: NauticalMiles {
        switch self {
        case .fourEngineAirliner, .widebody: 1.15
        case .narrowbody: 0.8
        case .businessJet, .jetTransport, .propellerTransport, .fighter: 0.72
        // A Dash 8 lands on 800 meters.
        case .propellerAirliner: 0.42
        case .helicopter, .lightTwin, .longWing, .lightSingle: 0
        }
    }
}
