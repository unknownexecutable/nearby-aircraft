/// How controllers and passengers refer to the airlines that are seen most often.
///
/// The atlas contains all airlines of the world, but not the names that are used on the radio.
enum Airlines {
    static let telephonyNames: [(airline: ShortCode, name: String)] = [
        ("AAL", "AMERICAN"), ("ASA", "ALASKA"), ("UAL", "UNITED"), ("DAL", "DELTA"), ("SWA", "SOUTHWEST"),
        ("JBU", "JETBLUE"), ("FFT", "FRONTIER FLIGHT"), ("NKS", "SPIRIT WINGS"), ("HAL", "HAWAIIAN"),
        ("SKW", "SKYWEST"), ("QXE", "HORIZON AIR"), ("AAY", "ALLEGIANT"), ("SCX", "SUN COUNTRY"), ("ENY", "ENVOY"),
        ("RPA", "BRICKYARD"), ("JIA", "BLUE STREAK"), ("PDT", "PIEDMONT"), ("ASH", "AIR SHUTTLE"), ("FDX", "FEDEX"),
        ("UPS", "UPS"), ("GTI", "GIANT"), ("CKS", "CONNIE"), ("ABX", "ABEX"), ("ATN", "AIR TRANSPORT"),
        ("AMF", "AMFLIGHT"), ("CPA", "CATHAY"), ("KAL", "KOREANAIR"), ("AAR", "ASIANA"), ("EVA", "EVA"),
        ("CAL", "DYNASTY"), ("JAL", "JAPANAIR"), ("ANA", "ALL NIPPON"), ("CES", "CHINA EASTERN"),
        ("CSN", "CHINA SOUTHERN"), ("CCA", "AIR CHINA"), ("CHH", "HAINAN"), ("SIA", "SINGAPORE"),
        ("PAL", "PHILIPPINE"), ("QTR", "QATARI"), ("UAE", "EMIRATES"), ("ETD", "ETIHAD"), ("ELY", "ELAL"),
        ("ICE", "ICEAIR"), ("BAW", "SPEEDBIRD"), ("VIR", "VIRGIN"), ("EIN", "SHAMROCK"), ("AFR", "AIRFRANS"),
        ("KLM", "KLM"), ("DLH", "LUFTHANSA"), ("SWR", "SWISS"), ("CFG", "CONDOR"), ("IBE", "IBERIA"),
        ("FIN", "FINNAIR"), ("SAS", "SCANDINAVIAN"), ("QFA", "QANTAS"), ("ANZ", "NEW ZEALAND"), ("FJI", "PACIFIC"),
        ("VOI", "VOLARIS"), ("AMX", "AEROMEXICO"), ("CMP", "COPA"), ("ACA", "AIR CANADA"), ("WJA", "WESTJET"),
        ("JZA", "JAZZ"), ("EJA", "EXECJET"), ("LXJ", "FLEXJET"), ("BOE", "BOEING"), ("RCH", "REACH"),
        ("CLX", "CARGOLUX"), ("PAC", "POLAR"), ("NCA", "NIPPON CARGO"),
    ]

    private static let telephonyNamesByAirline = Dictionary(uniqueKeysWithValues: telephonyNames.map { ($0, $1) })

    static let icaoCodes: [ShortCode: ShortCode] = [
        "AA": "AAL", "AS": "ASA", "UA": "UAL", "DL": "DAL", "WN": "SWA", "B6": "JBU", "F9": "FFT", "NK": "NKS",
        "HA": "HAL", "OO": "SKW", "G4": "AAY", "SY": "SCX", "BA": "BAW", "AC": "ACA", "WS": "WJA", "LH": "DLH",
        "AF": "AFR", "KL": "KLM", "VS": "VIR", "EK": "UAE", "QR": "QTR", "JL": "JAL", "NH": "ANA", "KE": "KAL",
        "OZ": "AAR", "BR": "EVA", "CI": "CAL", "CX": "CPA", "SQ": "SIA", "QF": "QFA", "NZ": "ANZ", "AM": "AMX",
        "Y4": "VOI",
    ]

    /// The smaller airlines that fly for each large one in 2026, with callsigns of their own. A ticket for `UA 5432` can be for the
    /// flight `SKW5432`.
    static let partners: [ShortCode: [ShortCode]] = [
        "AAL": ["ENY", "SKW", "JIA", "PDT", "RPA"], "UAL": ["SKW", "RPA", "ASH", "GJS", "UCA"],
        "DAL": ["SKW", "EDV", "RPA"], "ASA": ["QXE", "SKW"], "ACA": ["JZA", "ROU"], "WJA": ["WEN"],
    ]

    /// The airlines that sell the tickets for the flights of a smaller one. Empty if it does that itself.
    static func sellers(for partner: ShortCode) -> [ShortCode] {
        partners.filter { $0.value.contains(partner) }.map(\.key)
    }

    /// The name on the radio for a three-letter ICAO code. `BAW` is `SPEEDBIRD`.
    static func telephonyName(of airline: ShortCode) -> String? { telephonyNamesByAirline[airline] }
}

extension ShortCode {
    /// Whether a callsign has the format that airlines use: three letters and a digit.
    public var isAirlineCallsign: Bool { isLetter(at: 0) && isLetter(at: 1) && isLetter(at: 2) && isDigit(at: 3) }

    /// How controllers say a callsign. `SWA535` is `SOUTHWEST 535`.
    public var spokenCallsign: String {
        guard isAirlineCallsign, let name = Airlines.telephonyName(of: prefix(3)) else { return string }
        return name + " " + dropFirst(3).string
    }
}
