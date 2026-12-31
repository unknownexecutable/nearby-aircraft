import Foundation
import Testing

@testable import NearbyAircraftCore

@Suite("Lists of aircraft")
struct ReadsbListTests {
    private let area = CoverageArea(center: Coordinate(clampingLatitude: 37.77, longitude: -122.42), radius: 35)

    private func reports(_ json: String) throws -> [PositionReport] {
        try JSONDecoder().decode(ReadsbList<ReadsbAircraft>.self, from: Data(json.utf8)).reports(
            at: .zero,
            around: area
        )
    }

    /// Returns the report about an aircraft with an additional or a changed field.
    private func report(_ key: String, _ value: Any) throws -> PositionReport? {
        var aircraft: [String: Any] = ["hex": "a1b2c3", "lat": 37.8, "lon": -122.4, "alt_baro": 3000]
        aircraft[key] = value
        let json = try JSONSerialization.data(withJSONObject: ["ac": [aircraft]])
        return try reports(String(decoding: json, as: UTF8.self)).first
    }

    @Test("match the reference data")
    func matchesReference() throws {
        var position = LargestDifference()
        let references: [MergedScansReference] = try TestFiles.reference("merged-scans")
        for (index, reference) in references.enumerated() {
            #expect(reference.secondList.now?.timeIntervalSince1970 == reference.date)
            let reports = reference.reports(in: reference.secondList, at: .zero)
            #expect(reports.count == reference.secondReports.count, "case \(index)")
            for (report, expected) in zip(reports, reference.secondReports) {
                let context = "case \(index), aircraft \(report.address)"
                let name = report.callsign.isEmpty ? report.registration : report.callsign
                #expect(report.address == expected.address)
                #expect(name.string == expected.name, "\(context)")
                #expect(report.type == expected.type, "\(context)")
                #expect(report.category == expected.category, "\(context)")
                #expect(report.altitude == expected.altitude.altitude, "\(context)")
                #expect(report.verticalRate == expected.verticalRate, "\(context)")
                #expect(report.selectedAltitude == expected.selectedAltitude, "\(context)")
                #expect(report.groundSpeed ?? 0 == expected.groundSpeed, "\(context)")
                #expect(report.heading == expected.heading, "\(context)")
                #expect(report.selectedHeading == expected.selectedHeading, "\(context)")
                #expect(report.isMilitary == expected.isMilitary, "\(context)")
                #expect(report.squawk?.isDistressSignal ?? false == expected.isInDistress, "\(context)")
                let point = LocalProjection(center: reference.location).point(of: report.position)
                position.add(point, expected.position, context)
            }
        }
        #expect(position.value < 1e-9, "miles: \(position)")
        #expect(references.map(\.secondReports.count).reduce(0, +) > 400)
    }

    @Test("contain the wind only if both its direction and its speed are known")
    func readsWind() throws {
        let fields = [#""wd":290,"ws":45"#, #""wd":290"#, #""ws":45"#, #""wd":720,"ws":45"#]
        let winds = try fields.map { field in
            try #require(try reports(#"{"ac":[{"hex":"a00001","lat":37.8,"lon":-122.4,\#(field)}]}"#).first).wind
        }
        #expect(winds.map(\.?.direction) == [290, nil, nil, nil])
        #expect(winds.map(\.?.speed) == [45, nil, nil, nil])
    }

    @Test("contain altitudes above sea level, corrected with the pressure of the region")
    func correctsAltitudes() throws {
        // Airliners at cruising altitude use the standard pressure, which says nothing about the weather.
        let airliners = (0..<9).map { number in
            #"{"hex":"a0000\#(number)","lat":37.8,"lon":-122.4,"alt_baro":35000,"nav_qnh":1013.6}"#
        }
        let others = [
            #"{"hex":"b00001","lat":37.8,"lon":-122.4,"alt_baro":2000,"nav_qnh":1030.4}"#,
            #"{"hex":"b00002","lat":37.8,"lon":-122.5,"alt_baro":2000}"#,
            #"{"hex":"b00003","lat":37.8,"lon":-122.6,"alt_baro":2000,"nav_qnh":948.8}"#,
        ]
        let reports = try reports(#"{"ac":[\#((airliners + others).joined(separator: ","))]}"#)
        let altitudes = Dictionary(uniqueKeysWithValues: reports.map { ($0.address.digits, $0.altitude) })
        #expect(altitudes["b00001"] == .feet(2468))
        #expect(altitudes["b00002"] == .feet(2468))
        #expect(altitudes["b00003"] == .feet(2468), "The crew has set the wrong pressure.")
        #expect(altitudes["a00000"] == .feet(35_000))
    }

    @Test("contain the same altitude after a crew has changed to the standard pressure")
    func ignoresStandardPressure() throws {
        func altitude(setting: Double) throws -> Altitude? {
            let entries = [("a00001", 990.0), ("a00002", 990.8), ("b00001", setting)].map { address, setting in
                #"{"hex":"\#(address)","lat":51.5,"lon":-0.5,"alt_baro":6000,"nav_qnh":\#(setting)}"#
            }
            return try reports(#"{"ac":[\#(entries.joined(separator: ","))]}"#).last?.altitude
        }
        #expect(try altitude(setting: 990.8) == altitude(setting: 1013.6))
    }

    @Test("contain altitudes that are corrected for each region if they come from all over the world")
    func correctsAltitudesPerRegion() throws {
        let json = """
            {"ac":[{"hex":"a00001","lat":37.8,"lon":-122.4,"alt_baro":2000,"nav_qnh":1030.4},
            {"hex":"a00002","lat":37.8,"lon":-122.5,"alt_baro":2000},
            {"hex":"b00001","lat":51.5,"lon":-0.5,"alt_baro":2000,"nav_qnh":996.1},
            {"hex":"b00002","lat":51.4,"lon":-0.4,"alt_baro":2000},
            {"hex":"c00001","lat":-33.9,"lon":151.2,"alt_baro":2000}]}
            """
        let list = try JSONDecoder().decode(ReadsbList<ReadsbAircraft>.self, from: Data(json.utf8))
        let altitudes = list.reports(at: .zero, around: nil).map { $0.altitude.feet?.rounded() }
        #expect(altitudes[0] == 2468)
        #expect(altitudes[1] == 2468)
        #expect(altitudes[2] == altitudes[3])
        #expect(try #require(altitudes[3]) < 1600)
        #expect(altitudes[4] == 2000, "Nobody nearby has sent the pressure.")
    }

    @Test("contain no speed that the aircraft cannot have")
    func ignoresImpossibleSpeeds() throws {
        func speed(_ reported: Double, type: String) throws -> Knots? {
            let entry = #"{"hex":"a00001","lat":37.8,"lon":-122.4,"t":"\#(type)","gs":\#(reported)}"#
            return try #require(reports(#"{"ac":[\#(entry)]}"#).first).groundSpeed
        }
        #expect(try speed(1696, type: "C172") == nil)
        #expect(try speed(1696, type: "") == nil)
        #expect(try speed(645, type: "B77W") == 645)
        #expect(try speed(912, type: "F16") == 912)
    }

    @Test("contain transponder codes as text or as a number, which has lost its leading zeros")
    func readsSquawks() throws {
        #expect(try report("squawk", "0017")?.squawk == Squawk("0017"))
        #expect(try report("squawk", 17)?.squawk == Squawk("0017"))
        #expect(try report("squawk", "9999")?.squawk == nil)
        #expect(try report("squawk", 12.5)?.squawk == nil)
    }

    @Test(
        "tell where a position comes from",
        arguments: [
            ("adsb_icao", PositionSource.adsb), ("adsb_icao_nt", .adsb), ("mlat", .mlat), ("tisb_other", .tisb),
            ("adsr_icao", .adsr), ("adsc", .adsc), ("mode_s", .other), ("", .other),
        ]
    )
    func readsSource(type: String, source: PositionSource) throws {
        #expect(try report("type", type)?.source == source)
    }

    @Test("contain the course that the server has calculated if the aircraft does not send it")
    func readsHeadings() throws {
        #expect(try report("track", 90)?.heading == 90)
        #expect(try report("calc_track", 80)?.heading == 80)
        #expect(try report("true_heading", 70)?.heading == 70)
    }

    @Test("contain the bank angle where a radar has asked for it")
    func readsBankAngle() throws {
        #expect(try report("roll", -23.2)?.rollAngle == -23.2)
        #expect(try report("roll", 170)?.rollAngle == nil, "Nobody can predict aerobatics.")
        #expect(try report("track", 90)?.rollAngle == nil)
    }

    @Test("contain registrations as air forces write them", arguments: ["54+01", "T.23-01", "ZM401"])
    func readsRegistrations(registration: String) throws {
        #expect(try report("r", registration)?.registration.string == registration)
    }

    @Test("say whether an aircraft is military")
    func readsMilitaryFlag() throws {
        #expect(try report("dbFlags", 1)?.isMilitary == true)
        #expect(try report("dbFlags", 9)?.isMilitary == true)
        #expect(try report("dbFlags", 2)?.isMilitary == false)
    }

    @Test("omit vehicles on airports and obstacles", arguments: ["C0", "C1", "C2", "C5"])
    func omitsVehicles(category: String) throws {
        #expect(try report("category", category) == nil)
        #expect(try report("category", "A1") != nil)
    }

    @Test("omit vehicles and towers without a category")
    func omitsSimpleTransmitters() throws {
        func count(altitude: String) throws -> Int {
            try reports(
                #"{"ac":[{"hex":"a1b2c3","lat":37.8,"lon":-122.4,"type":"adsb_icao_nt","alt_baro":\#(altitude)}]}"#
            ).count
        }
        #expect(try count(altitude: #""ground""#) == 0)
        #expect(try count(altitude: "3000") == 1, "Some gliders have such a transmitter.")
    }

    @Test(
        "ignore what a transponder sends as long as nobody has entered a callsign",
        arguments: ["00000000", "0000", "@@@@@@@@"]
    )
    func ignoresMissingCallsigns(text: String) throws {
        #expect(try report("flight", text)?.callsign == .empty)
    }

    @Test("contain the registration as the callsign without the dot of some transponders")
    func ignoresDots() throws {
        #expect(try report("flight", ".N946JL ")?.callsign == "N946JL")
    }

    @Test("ignore a callsign without letters if the registration is known")
    func ignoresNumbers() throws {
        func callsign(registration: String) throws -> ShortCode? {
            try reports(
                #"{"ac":[{"hex":"a1b2c3","lat":37.8,"lon":-122.4,"flight":"1212    ","r":"\#(registration)"}]}"#
            ).first?.callsign
        }
        #expect(try callsign(registration: "N662UA") == .empty)
        #expect(try callsign(registration: "") == "1212")
    }

    @Test("name the operator, unless the owner has asked to limit the display of its flights")
    func readsRestrictions() throws {
        func details(databaseFlags: Int) throws -> AircraftDetails? {
            try reports(
                #"{"ac":[{"hex":"a1b2c3","lat":37.8,"lon":-122.4,"ownOp":"US ARMY","year":"1987","dbFlags":\#(databaseFlags)}]}"#
            ).first?.details
        }
        #expect(try details(databaseFlags: 1)?.operator == "US ARMY")
        #expect(try details(databaseFlags: 4)?.operator == "")
        #expect(try details(databaseFlags: 9)?.operator == "")
        #expect(try details(databaseFlags: 9)?.year == "1987")
    }

    // MARK: Real traffic

    @Test(
        "contain every aircraft of real traffic, but no vehicles",
        arguments: [("los-angeles", 145, 2, 61), ("london", 110, 8, 43)]
    )
    func readsRealTraffic(place: String, entryCount: Int, vehicleCount: Int, groundCount: Int) throws {
        let list = try TestFiles.recordedTraffic(place)
        let reports = list.reports(at: .zero, around: nil)
        #expect(list.aircraft.count == entryCount)
        #expect(reports.count == entryCount - vehicleCount)
        #expect(Set(reports.map(\.address)).count == reports.count)
        #expect(reports.count { $0.altitude.isGround } == groundCount)
    }

    // MARK: Incomplete and impossible values

    @Test("omit aircraft whose position is missing or older than a minute")
    func omitsLostAircraft() throws {
        #expect(try report("seen_pos", 61) == nil)
        #expect(try report("seen_pos", 12)?.timestamp == Timestamp(seconds: -12))
        #expect(try report("lat", NSNull()) == nil)
        #expect(try report("lon", 181) == nil)
        #expect(try report("hex", "zzzzzz") == nil)
    }

    @Test("keep the other aircraft if an entry makes no sense")
    func skipsInvalidEntries() throws {
        let entry = #"{"hex":"a00001","lat":37.8,"lon":-122.4}"#
        let addresses = try reports(#"{"ac":[5,"x",null,[],{},{"hex":7},\#(entry)]}"#).map(\.address.digits)
        #expect(addresses == ["a00001"])
        #expect(throws: DecodingError.self) { try reports(#"{"ac":7}"#) }
        #expect(throws: DecodingError.self) { try reports(#"{"error":"busy"}"#) }
    }

    @Test("ignore values of the wrong type or outside of the possible range")
    func ignoresImpossibleValues() throws {
        let values: [Any] = [NSNull(), "x", "", -1e9, 1e12, [String: Any](), [1, 2], true, "\u{0}\u{1F680}"]
        let keys = [
            "flight", "r", "t", "category", "alt_baro", "alt_geom", "gs", "track", "true_heading", "baro_rate",
            "nav_heading", "nav_qnh", "nav_altitude_mcp", "dbFlags", "squawk", "desc", "ownOp", "year",
        ]
        for key in keys {
            for value in values {
                let report = try #require(try report(key, value), "\(key): \(value)")
                #expect((0...2600).contains(report.groundSpeed ?? 0), "\(key): \(value)")
                #expect(abs(report.verticalRate) <= 40_000, "\(key): \(value)")
                #expect((0...150_000).contains(report.altitude.feet ?? 0), "\(key): \(value)")
                #expect(report.type.count <= 4, "\(key): \(value)")
            }
        }
    }

    @Test("contain a time in seconds or milliseconds")
    func readsTimes() throws {
        func time(_ json: String) throws -> TimeInterval? {
            try JSONDecoder().decode(ReadsbList<ReadsbAircraft>.self, from: Data(json.utf8)).now?.timeIntervalSince1970
        }
        #expect(try time(#"{"now":1798166589.5,"aircraft":[]}"#) == 1_798_166_589.5)
        #expect(try time(#"{"now":1798166589500,"ac":[]}"#) == 1_798_166_589.5)
        #expect(try time(#"{"now":"soon","ac":[]}"#) == nil)
        #expect(try time(#"{"ac":[]}"#) == nil)
    }

    // MARK: Instruments

    @Test("contain the readings of the instruments")
    func readsInstruments() throws {
        let json = """
            {"ac":[{"hex":"a00001","ias":281,"tas":455,"mach":0.78,"roll":-12.3,"wd":290,"ws":45,"oat":-52,
            "alt_baro":36000,"nav_modes":["autopilot","lnav","hover"],"emergency":"none","rc":0,"nac_p":12,
            "nav_heading":0,"messages":28465}]}
            """
        let list = try JSONDecoder().decode(ReadsbList<ReadsbInstruments>.self, from: Data(json.utf8))
        let readings = try #require(list.aircraft.first).readings
        #expect(readings.indicatedAirspeed == 281)
        #expect(readings.mach == 0.78)
        #expect(readings.rollAngle == -12.3)
        #expect(readings.outsideAirTemperature == -52)
        #expect(readings.autopilotModes == [.autopilot, .lateralNavigation], "Unknown modes are ignored.")
        #expect(readings.emergency == nil)
        #expect(readings.containmentRadius == nil)
        #expect(readings.positionAccuracy == nil)
        #expect(readings.selectedHeading == nil)
        #expect(readings.messageCount == 28_465)
        #expect(readings.tailwind(on: 110).map { $0.rounded() } == 45)
        #expect(readings.tailwind(on: 290).map { $0.rounded() } == -45)
    }
}
