import Testing

@testable import NearbyAircraftCore

@Suite("Short code")
struct ShortCodeTests {
    @Test("keeps letters, digits, hyphens and underscores, and converts to uppercase")
    func sanitizes() {
        #expect(ShortCode("swa535  ").string == "SWA535")
        #expect(ShortCode("a b-c_d!").string == "AB-C_D")
    }

    @Test("is truncated to eight characters")
    func truncates() {
        #expect(ShortCode("123456789").string == "12345678")
        #expect(ShortCode("").isEmpty)
    }

    @Test("can be compared and split without converting it to a string")
    func comparesAndSplits() {
        let code: ShortCode = "SWA535"
        #expect(code.hasPrefix("SWA"))
        #expect(!code.hasPrefix("SWA1"))
        #expect(code.hasPrefix(""))
        #expect(code.prefix(3) == "SWA")
        #expect(code.dropFirst(3) == "535")
        #expect(ShortCode("AB") < ShortCode("B"))
        #expect(code.isLetter(at: 0) && !code.isDigit(at: 0))
        #expect(code.isDigit(at: 3) && !code.isLetter(at: 3))
    }

    @Test(
        "is the callsign of an airline flight if it begins with three letters and a digit",
        arguments: [
            ("SWA535", true), ("BAW4K", true), ("N123AB", false), ("DABCD", false), ("A1B234", false), ("DLH", false),
        ]
    )
    func recognizesAirlines(code: ShortCode, isAirlineCallsign: Bool) {
        #expect(code.isAirlineCallsign == isAirlineCallsign)
    }
}

@Suite("Aircraft address")
struct AircraftAddressTests {
    @Test("is parsed from six hexadecimal digits in any case")
    func parsesDigits() {
        #expect(AircraftAddress("ABCDEF")?.description == "abcdef")
        #expect(AircraftAddress("0000ff")?.digits == "0000ff")
        #expect(AircraftAddress("abcde") == nil)
        #expect(AircraftAddress("abcdeg") == nil)
    }

    @Test("with a tilde has been made up by a ground station")
    func recognizesSyntheticAddresses() {
        #expect(AircraftAddress("~abcdef")?.isSynthetic == true)
        #expect(AircraftAddress("abcdef")?.isSynthetic == false)
        #expect(AircraftAddress("~abcdef")?.description == "~abcdef")
        #expect(AircraftAddress("~abcdef") != AircraftAddress("abcdef"))
    }
}

@Suite("Squawk")
struct SquawkTests {
    @Test("consists of exactly four octal digits")
    func parsesDigits() {
        #expect(Squawk("7700") == .emergency)
        #expect(Squawk("0012")?.description == "0012")
        for text in ["", "770", "77000", "7780", "x700"] { #expect(Squawk(text) == nil, "\(text)") }
    }
}

@Suite("Flight identifier")
struct FlightIdentifierTests {
    @Test(
        "of an airline can be its name or the two characters on a ticket, one of which can be a digit",
        arguments: [
            ("ryanair 1234", "RYR1234"), ("british airways 286", "BAW286"), ("B6 123", "JBU123"), ("9W 123", "JAI123"),
            ("U21234", "EZY1234"),
            ("5X 76", "UPS76"),
        ]
    )
    func knowsAirlines(text: String, callsign: ShortCode) {
        #expect(FlightIdentifier.candidates(for: text).contains(callsign))
    }

    @Test(
        "of a flight only includes what matches the whole text",
        arguments: [
            ("FR 1234", ["RYR1234"]), ("BA 286", ["BAW286"]), ("U2 1234", ["EZY1234", "UFS1234"]),
            // A hyphen can also be a typing error in the number of a ticket.
            ("DL-0012", ["DL-0012", "DAL12"]), ("D-AIMA", ["D-AIMA"]), ("evac21", ["EVAC21"]), ("ZZ 12", ["ZZ12"]),
            // Several airlines have this word in their name, but none begins with it.
            ("arabia 7", ["ARABIA7"]),
            ("286", []), ("lufthansa", []),
        ] as [(String, [ShortCode])]
    )
    func findsFlights(text: String, flights: [ShortCode]) { #expect(FlightIdentifier.flights(for: text) == flights) }

    @Test(
        "of a flight with four digits can belong to a partner of the airline, but only one that flies for no other airline",
        arguments: [
            ("UA 5432", ["UAL5432", "ASH5432", "GJS5432", "UCA5432"]), ("delta 4012", ["DAL4012", "EDV4012"]),
            ("AC8123", ["ACA8123", "JZA8123", "ROU8123"]), ("UA 123", ["UAL123"]), ("WN 2121", ["SWA2121"]),
            ("SKW5432", ["SKW5432"]),
        ] as [(String, [ShortCode])]
    )
    func knowsPartners(text: String, flights: [ShortCode]) { #expect(FlightIdentifier.flights(for: text) == flights) }

    @Test("of a flight that the user searches for can belong to any partner of the airline")
    func suggestsAllPartners() {
        #expect(
            FlightIdentifier.candidates(for: "UA 5432").prefix(6)
                == ["UAL5432", "SKW5432", "RPA5432", "ASH5432", "GJS5432", "UCA5432"]
        )
    }

    @Test(
        "of an aircraft has no hyphen in some countries",
        arguments: ["N172SP", "JA801A", "JA8089", "HL7611", "UK75001", "YV1004", "HI1033"]
    )
    func knowsRegistrationsWithoutHyphen(registration: ShortCode) {
        #expect(FlightIdentifier.flights(for: registration.string.lowercased()).first == registration)
        #expect(FeedQuery.named([registration]) == [.registrations([registration])])
    }

    @Test("of an unknown kind is searched for as a callsign and as a registration")
    func searchesForBoth() {
        #expect(FeedQuery.named(["ZM401"]) == [.callsigns(["ZM401"]), .registrations(["ZM401"])])
        #expect(FeedQuery.named(["UAL1", "LONDON", "SKW1"]) == [.callsigns(["UAL1", "SKW1"])])
        #expect(FeedQuery.named(["JA8089", "JAT8089"]) == [.registrations(["JA8089"]), .callsigns(["JAT8089"])])
        #expect(FeedQuery.named(["LONDON"]).isEmpty)
        #expect(FeedQuery.named(["54+01"]).isEmpty)
    }
}

@Suite("Callsigns, compared with the reference data")
struct CallsignReferenceTests {
    private struct Reference: Decodable {
        /// How controllers say each callsign.
        let spoken: [String: String]
        /// The callsign or registration in a typed text.
        let parsed: [String: String]
        let isRegistration: [String: Bool]
    }

    private let reference: Reference

    init() throws { reference = try TestFiles.reference("callsigns") }

    @Test("agree on how callsigns are spoken")
    func speaks() {
        for (callsign, expected) in reference.spoken {
            #expect(ShortCode(callsign).spokenCallsign == expected, "\(callsign)")
        }
    }

    @Test("agree on what users mean when they type a flight")
    func parses() {
        for (text, expected) in reference.parsed { #expect(FlightIdentifier.parse(text) == expected, "\(text)") }
        for (text, expected) in reference.isRegistration {
            #expect(FlightIdentifier.isRegistration(text) == expected, "\(text)")
        }
    }
}
