import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

@Suite("Atlas")
struct AtlasTests {
    private let atlas = Atlas.bundled
    private let burbank = Coordinate(clampingLatitude: 34.18, longitude: -118.33)

    // MARK: Airports

    @Test("knows airports with their properties")
    func knowsAirports() throws {
        let airport = try #require(atlas.airport("LAX"))
        #expect(airport.iata == "LAX")
        #expect(airport.icao == "KLAX")
        #expect(airport.name.contains("Los Angeles"))
        #expect(airport.city == "Los Angeles")
        #expect(airport.country == "US")
        #expect(airport.kind == .large)
        #expect(airport.hasScheduledService)
        #expect((90...140).contains(airport.elevation))
        #expect(airport.coordinate.distance(to: Coordinate(clampingLatitude: 33.9425, longitude: -118.408)) < 0.5)
    }

    @Test("finds airports by their IATA or ICAO code")
    func findsAirportsByCode() {
        #expect(atlas.airport("LAX") == atlas.airport("KLAX"))
        #expect(atlas.airport("EGLL")?.iata == "LHR")
        #expect(atlas.airport("ZRH")?.icao == "LSZH")
        #expect(atlas.airport("") == nil)
        #expect(atlas.airport("QQQQQQ") == nil)
    }

    @Test("contains the public airports of the United States that have no code of the ICAO, but no private airstrips")
    func containsPublicAirports() {
        #expect(atlas.airport("KRNM")?.name == "Ramona Airport")
        #expect(atlas.airport("KAJO")?.city == "Corona")
        #expect(atlas.airport("CA35") == nil)
    }

    @Test("contains only airports that exist")
    func leavesOutMistakes() {
        let world = BoundingBox(south: -90, north: 90, west: -180, width: 360)
        let airports = atlas.airports(in: world, atLeast: .heliport, limit: 20_000)
        #expect(airports.count > 12_000)
        for airport in airports {
            let name = airport.name.lowercased()
            #expect(!["duplicate", "bogus", "[closed]"].contains { name.contains($0) }, "\(airport.name)")
            if airport.kind == .large { #expect(!atlas.runways(of: airport).isEmpty, "\(airport.name)") }
        }
    }

    @Test("finds the airports in an area, also across the antimeridian")
    func findsAirportsByLocation() {
        func codes(_ center: Coordinate, _ radius: NauticalMiles, _ kind: Atlas.Airport.Kind) -> [ShortCode] {
            atlas.airports(in: BoundingBox(around: center, radius: radius), atLeast: kind, limit: 500).map(\.code)
        }
        #expect(codes(burbank, 20, .large).first == "LAX")
        #expect(codes(burbank, 20, .medium).contains("BUR"))
        #expect(codes(burbank, 60, .small).count > 15)
        let fiji = Coordinate(clampingLatitude: -17, longitude: 179.9)
        #expect(Set(codes(fiji, 200, .small)).isSuperset(of: ["NAN", "TVU"]), "East and west of the line")
    }

    // MARK: Runways

    @Test("knows the runways of an airport")
    func knowsRunways() throws {
        let runways = atlas.runways(of: try #require(atlas.airport("SFO")))
        #expect(runways.map(\.id) == ["10L/28R", "10R/28L", "1R/19L", "1L/19R"])
        let longest = try #require(runways.first)
        #expect(try (11_500...12_000).contains(#require(longest.length)))
        #expect(longest.surface == .paved)
        #expect(longest.isLighted)
        // The source gives neither the length nor the width.
        let linz = try #require(atlas.airport("LNZ"))
        let unknown = try #require(atlas.runways(of: linz).last)
        #expect(unknown.length == nil && unknown.width == nil)
    }

    @Test(
        "knows how long a runway is, although some coordinates are old and an area can have its center far away",
        arguments: [("FAE 30", 62.06, -7.28, 5905), ("CLD 24", 34.0, -118.2, 4897), ("LCY 27", 52.5, 0.05, 4948)]
            as [(String, Degrees, Degrees, Feet)]
    )
    func knowsRunwayLength(name: String, latitude: Degrees, longitude: Degrees, length: Feet) throws {
        let center = Coordinate(clampingLatitude: latitude, longitude: longitude)
        let runway = try #require(atlas.runways(around: center, radius: 100).runways.first { $0.name == name })
        #expect(abs(runway.length * feetPerNauticalMile - length) < 50)
    }

    @Test("ranks the runways of an area by the importance of their airports")
    func ranksRunways() {
        let runways = atlas.runways(around: burbank, radius: 40).runways
        let ranks = Dictionary(grouping: runways) { $0.name.prefix(4) }.mapValues { Set($0.map(\.airportRank)) }
        #expect(ranks.count > 8)
        #expect(ranks.values.allSatisfy { $0.count == 1 }, "All runways of an airport have the same rank.")
        #expect(ranks["LAX "] == [0])
        #expect(Set(ranks.values.flatMap { $0 }) == Set(0...8))
    }

    @Test("knows that a landing can begin a third of a mile behind the end of a runway")
    func readsDisplacedThresholds() throws {
        let sanDiego = try #require(atlas.airport("SAN"))
        let runways = atlas.runways(around: sanDiego.coordinate, radius: 2).runways
        let west = try #require(runways.first { $0.name == "SAN 27" })
        let east = try #require(runways.first { $0.name == "SAN 9" })
        let distance = hypot(west.threshold.x - east.threshold.x, west.threshold.y - east.threshold.y)
        #expect(abs(west.length * 6076 - 9401) < 50)
        #expect(abs(distance * 6076 - (9401 - 1801 - 997)) < 50)
        // Aircraft take off from the end of the runway.
        let end = west.closestPoint(to: LocalPoint(x: west.threshold.x + 5, y: west.threshold.y))
        #expect(abs(hypot(end.x - west.threshold.x, end.y - west.threshold.y) * 6076 - 1801) < 10)
    }

    @Test("has no runway that is longer on the map than any real one")
    func rejectsWrongCoordinates() {
        let ends = atlas.query(
            "SELECT latitude1, longitude1, latitude2, longitude2 FROM runway WHERE latitude1 IS NOT NULL"
        ) { row in
            [0, 2].map { Coordinate(clampingLatitude: row.real($0), longitude: row.real($0 + 1)) }
        }
        #expect(ends.count > 9000)
        #expect(ends.allSatisfy { $0[0].distance(to: $0[1]) < 10 })
    }

    @Test("has the same runways as OpenStreetMap, an independent source")
    func agreesWithOpenStreetMap() throws {
        let largeAirports = ["SFO", "OAK", "LAX", "LGB", "BUR", "SEA", "BFI"]
        let maps: [String: ReferenceMap] = try TestFiles.reference("runways")
        for map in maps.values {
            let runways = atlas.runways(around: map.location, radius: 40).runways
            #expect(runways.allSatisfy { $0.airportRank <= 8 && $0.length > 0 })

            let recorded = map.runways.filter {
                largeAirports.contains(String($0.name.prefix(3))) && $0.length > 0.8
            }
            #expect(recorded.count >= 6)
            for expected in recorded {
                let candidates = runways.filter { runway in
                    let (a, b) = (runway.threshold, expected.threshold)
                    // OpenStreetMap contains the ends of the runways, and some thresholds are behind them.
                    return hypot(a.x - b.x, a.y - b.y) < 0.3 + runway.displacement
                        && runway.name.prefix(3) == expected.name.prefix(3)
                        && abs(signedDegrees(runway.heading - expected.heading)) < 1.5
                }
                #expect(candidates.contains { abs($0.length - expected.length) < 0.35 }, "\(expected.name)")
            }
        }
    }

    @Test("finds the runways that an aircraft could land on anywhere in the world")
    func findsNearbyRunways() throws {
        func names(_ latitude: Degrees, _ longitude: Degrees) throws -> [String] {
            let position = Coordinate(clampingLatitude: latitude, longitude: longitude)
            let cells = RunwayCells(around: [position], in: BoundingBox(around: position, radius: 1))
            let nearby = try #require(cells[position])
            #expect(nearby.projection.point(of: position).distance < 25)
            return nearby.runways.map(\.name)
        }
        #expect(try names(33.9, -118.2).contains("LAX 25L"))
        #expect(try names(51.5, -0.3).contains("LHR 27R"))
        #expect(try names(48.5, -0.3).allSatisfy { !$0.hasPrefix("LHR") }, "France is on the same meridian.")
        #expect(try names(-16.6, -179.8).contains("TVU 29"), "The airport is on the other side of the antimeridian.")
        #expect(try names(-90, 180) == ["NZSP 02T", "NZSP 20T"], "The research station at the South Pole")
        #expect(try names(20, -40).isEmpty)
    }

    @Test("finds the same runways for each aircraft on a map as for a single one")
    func findsRunwaysOnMap() throws {
        let bounds = BoundingBox(around: Coordinate(clampingLatitude: 40, longitude: -75), radius: 200)
        var random = SeededGenerator(seed: 1)
        let positions = (0..<300).map { _ in
            Coordinate(
                clampingLatitude: .random(in: bounds.south...bounds.north, using: &random),
                longitude: bounds.west + .random(in: 0...bounds.width, using: &random)
            )
        }
        let first = RunwayCells(around: Array(positions.prefix(150)), in: bounds)
        #expect(first[positions[0]] != nil)
        let cells = RunwayCells(around: positions, in: bounds, previous: first)
        for position in positions {
            let area = BoundingBox(around: position, radius: 1)
            let expected = try #require(RunwayCells(around: [position], in: area)[position])
            #expect(cells[position]?.runways == expected.runways)
        }
    }

    // MARK: Search

    private func airports(_ text: String, near location: Coordinate? = nil) -> [ShortCode] {
        atlas.airports(matching: SearchQuery(text), near: location, limit: 5).map(\.airport.code)
    }

    @Test(
        "finds airports by code, name and city",
        arguments: [
            ("lax", "LAX"), ("KLAX", "LAX"), ("los ang", "LAX"), ("angeles los", "LAX"), ("heathrow", "LHR"),
            ("zürich", "ZRH"), ("Zurich", "ZRH"), ("Wrocław", "WRO"), ("wroclaw", "WRO"),
        ]
    )
    func searchesAirports(text: String, code: ShortCode) {
        #expect(airports(text).first == code)
    }

    @Test(
        "finds airports however people write their names",
        arguments: [
            ("O'Hare", "ORD"), ("O\u{2019}Hare", "ORD"), ("ohare", "ORD"), ("o hare", "ORD"),
            ("coeur d alene", "COE"), ("dallas ft. worth", "DFW"), ("fort lauderdale", "FLL"), ("ft lauderdale", "FLL"),
            ("st louis", "STL"), ("saint louis", "STL"), ("minneapolis st. paul", "MSP"), ("los angeles intl", "LAX"),
            ("edwards afb", "EDW"), ("edwards air force base", "EDW"), ("st. maarten", "SXM"), ("sint maarten", "SXM"),
            ("new york jfk", "JFK"), ("jfk airport", "JFK"), ("paris cdg", "CDG"),
            ("zuerich", "ZRH"), ("duesseldorf", "DUS"), ("tromsoe", "TOS"), ("aalesund", "AES"),
        ]
    )
    func toleratesSpellings(text: String, code: ShortCode) {
        #expect(airports(text).first == code)
    }

    @Test("finds everything by its own name", arguments: ["airport", "airline", "city"])
    func searchesOwnNames(table: String) {
        let rows = atlas.query("SELECT name, search_text FROM \(table)", []) { ($0.text(0), $0.text(1)) }
        #expect(rows.count > 5000)
        for (name, searchText) in rows where name.contains(where: { !$0.isASCII || $0.isPunctuation }) {
            let words = SearchQuery(name).words
            #expect(!words.isEmpty && words.allSatisfy { searchText.contains(" \($0)") }, "\(name)")
        }
    }

    @Test("finds airports by alternative names")
    func searchesAlternativeNames() {
        #expect(Set(airports("nyc")).isSuperset(of: ["JFK", "LGA"]))
        #expect(airports("sao paulo").contains("GRU"))
        #expect(airports("São Paulo").contains("GRU"))
    }

    @Test(
        "lists the most important airport first, wherever its name contains the text",
        arguments: [
            ("bush", "IAH"), ("kennedy", "JFK"), ("logan", "BOS"), ("london", "LHR"), ("new york", "JFK"),
            ("orly", "ORY"), ("sky harbor", "PHX"), ("tokyo", "HND"), ("kenn", "JFK"),
        ]
    )
    func prefersImportantAirports(text: String, code: ShortCode) {
        #expect(airports(text, near: burbank).first == code)
    }

    @Test("prefers codes to names, and then airports close to the user")
    func ranksAirports() {
        let sanFrancisco = Coordinate(clampingLatitude: 37.6, longitude: -122.4)
        #expect(airports("san", near: sanFrancisco).first == "SAN")
        #expect(airports("san", near: sanFrancisco)[1] == "SFO")
        #expect(airports("burbank", near: burbank).first == "BUR")
        let santaMonica = Coordinate(clampingLatitude: 34.02, longitude: -118.45)
        #expect(airports("santa m", near: santaMonica).first == "SMX", "No airline serves Santa Monica.")
    }

    @Test(
        "finds nothing for an empty or unknown text, or for one with wildcards",
        arguments: ["", "  ", "xqzzt", "%", "_"]
    )
    func findsNothing(text: String) {
        #expect(airports(text).isEmpty)
        #expect(atlas.cities(matching: SearchQuery(text), limit: 5).isEmpty)
        #expect(atlas.airlines(matching: SearchQuery(text), limit: 5).isEmpty)
    }

    @Test("finds the largest city with a name")
    func searchesCities() {
        #expect(atlas.cities(matching: SearchQuery("london"), limit: 1).first?.city.country == "GB")
        #expect(atlas.cities(matching: SearchQuery("paris"), limit: 1).first?.city.country == "FR")
        #expect(atlas.cities(matching: SearchQuery("york"), limit: 1).first?.city.name == "York")
        #expect(atlas.cities(matching: SearchQuery("copenhagen"), limit: 1).first?.city.name == "København")
        #expect(atlas.cities(matching: SearchQuery("bombay"), limit: 1).first?.city.name == "Mumbai")
        #expect(atlas.cities(matching: SearchQuery("washington dc"), limit: 1).first?.city.name == "Washington, D.C.")
    }

    @Test(
        "finds airlines whose names people write in two words",
        arguments: [
            ("jet blue", "JBU"), ("easy jet", "EZY"), ("west jet", "WJA"), ("sky west", "SKW"), ("air asia", "AXM"),
        ] as [(String, ShortCode)]
    )
    func joinsWords(text: String, icao: ShortCode) {
        #expect(atlas.airlines(matching: SearchQuery(text), limit: 5).contains { $0.airline.icao == icao })
    }

    @Test("finds airlines by name and by code")
    func searchesAirlines() {
        #expect(atlas.airlines(matching: SearchQuery("southwest"), limit: 5).first?.airline.icao == "SWA")
        #expect(atlas.airlines(matching: SearchQuery("dl"), limit: 5).contains { $0.airline.icao == "DAL" })
        #expect(atlas.airline(icao: "BAW")?.name == "British Airways")
        #expect(atlas.airline(icao: "BAW")?.radioName == "SPEEDBIRD")
        #expect(atlas.airline(icao: "BA") == nil)
        #expect(atlas.airlines(iata: "UA").contains { $0.icao == "UAL" })
    }

    // MARK: Aircraft types

    @Test("knows what the aircraft types look like from above")
    func knowsShapes() throws {
        func shape(_ code: ShortCode) throws -> AircraftShape? { try #require(atlas.aircraftType(code)).shape }
        #expect(try shape("C172") == .highWing)
        #expect(try shape("M600") == nil, "A Piper with a low wing, unlike the Maules M4 to M7.")
        #expect(try shape("M7") == .highWing)
        #expect(try shape("EUFI") == .canardDelta)
        #expect(try shape("DUOD") == .glider)
        #expect(try shape("H47") == .tandemRotors)
        #expect(try shape("J328") == nil, "Its engines are below the wing.")
        let bladeCounts = try (["R44", "AS50", "H60", "A139", "H53S", "B738"] as [ShortCode]).map {
            try #require(atlas.aircraftType($0)).bladeCount
        }
        #expect(bladeCounts == [2, 3, 4, 5, 7, 0])
        #expect(Set(atlas.aircraftTypes.values.compactMap(\.shape)) == Set(AircraftShape.allCases))
    }

    // MARK: Aircraft addresses

    @Test(
        "knows the country of an address",
        arguments: [
            ("a1b2c3", "US"), ("ae1234", "US"), ("406a1b", "GB"), ("400123", "BM"), ("3c6444", "DE"), ("4b1234", "CH"),
            ("~a1b2c3", nil), ("000001", nil),
        ]
    )
    func knowsCountries(address: String, country: String?) throws {
        #expect(try atlas.country(of: #require(AircraftAddress(address))) == country)
    }
}
