import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

@Suite("Traffic search")
struct TrafficSearchTests {
    private static let burbank = Coordinate(clampingLatitude: 34.18, longitude: -118.33)

    private static func report(
        _ address: UInt32,
        _ callsign: ShortCode,
        _ registration: ShortCode,
        _ type: ShortCode,
        _ details: (model: String, owner: String) = ("", ""),
        distance: NauticalMiles = 10
    ) -> PositionReport {
        let position = LocalProjection(center: burbank).coordinate(of: LocalPoint(x: distance, y: 0))
        return .test(AircraftAddress(rawValue: address), at: position) {
            $0.callsign = callsign
            $0.registration = registration
            $0.type = type
            $0.details = AircraftDetails(model: details.model, owner: details.owner, year: "", callsign: callsign)
        }
    }

    private let snapshot = TrackSnapshot(
        of: [
            report(0xA00001, "SWA535", "N8541W", "B738", ("BOEING 737-800", "SOUTHWEST AIRLINES CO")),
            report(0xA00002, "SWA5350", "N8542W", "B738", ("BOEING 737-800", "SOUTHWEST AIRLINES CO"), distance: 5),
            report(0xA00003, "DAL123", "N301DN", "A321"), report(0xA00004, "BAW286", "G-XLEA", "A388"),
            report(0x3C65A1, "DLH456", "D-AIMA", "A388", distance: 80), report(0xA00006, "", "N172SP", "C172"),
            report(0xA00007, "SWA1", "N7001W", "B737", ("BOEING 737-700", "SOUTHWEST AIRLINES CO"), distance: 2),
            report(0xAE0001, "RCH220", "05-5140", "C17", ("C-17A GLOBEMASTER III", "UNITED STATES AIR FORCE")),
            report(0x489001, "LOT123", "SP-LVA", "B38M", distance: 60), report(0x3F0001, "GAF123", "54+01", "A400"),
        ]
    )

    private func results(for text: String) -> [SearchResult] {
        TrafficSearch(for: text, in: snapshot, at: .zero, near: Self.burbank).results
    }

    /// Returns a short description of every result.
    private func names(for text: String) -> [String] {
        results(for: text).map { result in
            switch result {
            case .aircraft(let track): track.name
            case .airport(let airport): airport.code.string
            case .airline(let airline, let count): "\(airline.icao) (\(count))"
            case .type(let type, _, let count): "\(type) (\(count))"
            case .city(let city): city.name
            }
        }
    }

    @Test(
        "finds a flight in every common notation",
        arguments: [
            ("SWA535", "SWA535"), ("swa 535", "SWA535"), ("southwest 535", "SWA535"),
            ("Southwest Airlines 535", "SWA535"), ("WN535", "SWA535"), ("wn 535", "SWA535"),
            ("british airways 286", "BAW286"), ("ba286", "BAW286"), ("speedbird 286", "BAW286"),
            ("delta 123", "DAL123"), ("LO123", "LOT123"), ("lo 123", "LOT123"),
        ]
    )
    func findsFlights(text: String, callsign: String) {
        #expect(names(for: text).first == callsign)
    }

    @Test(
        "finds an aircraft by its registration or address",
        arguments: [
            ("n8541w", "SWA535"), ("N-8541W", "SWA535"), ("a00001", "SWA535"), ("daima", "DLH456"),
            ("d-aima", "DLH456"), ("D-AI", "DLH456"), ("055140", "RCH220"), ("n172sp", "N172SP"), ("54+01", "GAF123"),
            ("5401", "GAF123"),
        ]
    )
    func findsAircraft(text: String, name: String) {
        #expect(names(for: text).first == name)
    }

    @Test("finds aircraft by their transponder code")
    func findsSquawks() {
        let snapshot = TrackSnapshot(of: [
            .test { ($0.callsign, $0.squawk) = ("JBU1", .emergency) },
            .test(AircraftAddress(rawValue: 2)) { $0.squawk = .radioFailure },
        ])
        let results = TrafficSearch(for: "7700", in: snapshot, at: .zero, near: nil).results
        guard results.count == 1, case .aircraft(let track) = results[0] else {
            Issue.record("\(results)")
            return
        }
        #expect(track.callsign == "JBU1")
    }

    @Test("lists an exact match before others that only start with the text, and then the closest one")
    func prefersExactMatches() {
        #expect(names(for: "swa535").prefix(2) == ["SWA535", "SWA5350"])
        let flights = results(for: "swa").compactMap { result in
            if case .aircraft(let track) = result { track.name } else { nil }
        }
        #expect(flights == ["SWA1", "SWA5350", "SWA535"])
    }

    @Test("shows the same results in the same order after every update")
    func isStable() {
        let reports = (1...60 as ClosedRange<UInt32>).map { number in
            let model = number.isMultiple(of: 2) ? "BOEING 737-800" : "737-8H4"
            return Self.report(number, ShortCode("SWA\(number)"), "", "B738", (model, ""))
        }
        let updates = (1...5).map { _ in TrackSnapshot(of: reports) }
        let aircraft = updates.map { TrafficSearch(for: "swa", in: $0, at: .zero, near: nil).results.map(\.id) }
        #expect(aircraft[0].count > 20)
        #expect(Set(aircraft).count == 1)
        let models = updates.flatMap { TrafficSearch(for: "b738", in: $0, at: .zero, near: nil).results }.map {
            result in
            if case .type(_, let model, _) = result { model } else { "" }
        }
        #expect(models.count == 5)
        #expect(Set(models).count == 1)
    }

    @Test("lists a type before the callsigns that start with its code")
    func prefersTypes() {
        let snapshot = TrackSnapshot(
            of: [Self.report(0xA00001, "C17A", "", "B738"), Self.report(0xAE0001, "RCH220", "", "C17")]
        )
        let results = TrafficSearch(for: "c17", in: snapshot, at: .zero, near: nil).results
        guard case .type("C17", _, aircraftCount: 1) = results.first else {
            Issue.record("\(results)")
            return
        }
    }

    @Test("finds aircraft by the first two characters of a name, but not by a single one")
    func requiresTwoCharacters() {
        #expect(names(for: "n8").contains("SWA535"))
        #expect(results(for: "n").allSatisfy { if case .aircraft = $0 { false } else { true } })
    }

    @Test("finds types with the number of aircraft, by code and by name")
    func findsTypes() {
        #expect(names(for: "b738").contains("B738 (2)"))
        #expect(names(for: "boeing 737").contains("B738 (2)"))
        #expect(names(for: "boeing 737").contains("B737 (1)"))
        #expect(names(for: "globemaster").contains("C17 (1)"))
    }

    @Test("finds airlines with the number of aircraft, by code and by name")
    func findsAirlines() {
        #expect(names(for: "swa").contains("SWA (3)"))
        #expect(names(for: "southwest").contains("SWA (3)"))
        #expect(names(for: "lufthansa").contains("DLH (1)"))
        #expect(names(for: "LH").contains("DLH (1)"))
        #expect(names(for: "air force").contains("RCH220"), "The operator of an aircraft is searched as well.")
    }

    @Test("lists airlines that sell tickets before small airports, and those with aircraft in the air first")
    func ranksAirlines() {
        #expect(names(for: "southwest").prefix(3).contains("SWA (3)"))
        #expect(names(for: "delta").first == "DAL (1)")
        #expect(names(for: "united").first { $0.hasSuffix(")") } == "UAL (0)")
        #expect(names(for: "luft").first == "DLH (1)")
        #expect(names(for: "denver").first == "DEN")
    }

    @Test("finds airports and cities")
    func findsPlaces() {
        #expect(names(for: "lax").first == "LAX")
        #expect(names(for: "los angeles").contains("LAX"))
        #expect(names(for: "los angeles").contains("Los Angeles"))
        #expect(names(for: "burbank").first == "BUR")
        #expect(names(for: "ramona").first == "KRNM")
        #expect(names(for: "l70").first == "KL70", "Agua Dulce, as the FAA writes it")
        #expect(names(for: "l35").first == "RBF", "Big Bear City also has a code of the IATA.")
    }

    @Test("finds nothing for an empty or unknown text", arguments: ["", "  ", "qqxxzz"])
    func findsNothing(text: String) {
        #expect(results(for: text).isEmpty)
    }

    @Test(
        "gives every result its own identifier, as lists require",
        arguments: ["s", "san", "a3", "los angeles", "swa", "united"]
    )
    func hasUniqueIdentifiers(text: String) {
        let identifiers = results(for: text).map(\.id)
        #expect(!identifiers.isEmpty)
        #expect(Set(identifiers).count == identifiers.count)
    }

    @Test("knows how to ask the servers for an aircraft anywhere in the world")
    func suggestsQueries() {
        #expect(TrafficSearch.worldwideQueries(for: "southwest 535").first == .callsigns(["SWA535", "ASW535"]))
        #expect(TrafficSearch.worldwideQueries(for: "N172SP").first == .registrations(["N172SP"]))
        #expect(TrafficSearch.worldwideQueries(for: "d-aima").first == .registrations(["D-AIMA"]))
        #expect(TrafficSearch.worldwideQueries(for: "a1b2c3").contains(.address(AircraftAddress(rawValue: 0xA1B2C3))))
        #expect(TrafficSearch.worldwideQueries(for: "7700").contains(.squawk(.emergency)))
        for text in ["heathrow", "", "los angeles"] {
            #expect(TrafficSearch.worldwideQueries(for: text).isEmpty, "\(text)")
        }
    }
}
