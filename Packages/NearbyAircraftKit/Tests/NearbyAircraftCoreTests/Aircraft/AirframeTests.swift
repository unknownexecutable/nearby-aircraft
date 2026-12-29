import Testing

@testable import NearbyAircraftCore

@Suite("Airframe")
struct AirframeTests {
    @Test(
        "is known for common types",
        arguments: [
            (.helicopter, "R22 R44 B06 B407 AS50 EC35 A139 S76 H60 H47 V22"),
            (.propellerTransport, "C130 C30J A400 P3 AN12 DHC7 DC6 B17"),
            (.jetTransport, "C17 C5M IL76 A124 B463 RJ85 RJ1H E390"),
            (.fourEngineAirliner, "B744 B748 A388 A346 DC87 K35R E3TF B52"),
            (.widebody, "B763 B77W B789 A306 A333 A359 MD11"),
            (.narrowbody, "B737 B738 B39M B752 A320 A21N BCS3 E75L E190 P8 T204 CRJ9 E145 B712 B722 MD83 F100"),
            (.businessJet, "C25B C56X C68A C750 CL35 CL60 E35L E55P F2TH FA8X GLF6 GA6C GLEX H25B LJ45 PC24 HDJT SF50"),
            (.propellerAirliner, "AT76 DH8D SF34 B190 SW4 D228 L410 C160 C212 C295 DC3"),
            (.lightTwin, "BE58 BE9L BE20 B350 C310 C421 C337 P337 PA31 PA34 DA42 DHC6 P180 P38"),
            (.fighter, "F15 F16 F18S F22 F35 EUFI A10 T38 L39 B1"),
            (.longWing, "U2 Q4 Q9"),
            (.lightSingle, "C172 C208 J3 P28A P32R P32T PA46 AC11 BE36 M20P SR22 PC12 TBM9 AT8T RV7 P51 GLID BALL"),
        ] as [(Airframe, String)]
    )
    func knowsCommonTypes(airframe: Airframe, types: String) {
        for type in types.split(separator: " ") {
            #expect(Airframe(type: ShortCode(type), category: "", altitude: .unknown) == airframe, "\(type)")
        }
    }

    @Test("of gliders, balloons and drones is known from the emitter category", arguments: ["B1", "B2", "B6"])
    func knowsCategories(category: ShortCode) {
        #expect(Airframe(type: "", category: category, altitude: .feet(60_000)) == .lightSingle)
    }

    private struct Reference: Decodable {
        let category: ShortCode
        let altitude: ReferenceAltitude
        let airframe: Airframe
    }

    @Test("follows from the emitter category or the altitude if the type is unknown")
    func matchesReferenceForUnknownTypes() throws {
        let reference: [Reference] = try TestFiles.reference("airframes")
        for expected in reference {
            let airframe = Airframe(type: "ZZZZ", category: expected.category, altitude: expected.altitude.altitude)
            #expect(airframe == expected.airframe, "\(expected)")
        }
    }
}
