import Testing

@testable import NearbyAircraftCore

@Suite("Aircraft details")
struct AircraftDetailsTests {
    private func disclosedOperator(_ owner: String, _ callsign: ShortCode, isRestricted: Bool = false) -> String {
        AircraftDetails(model: "", owner: owner, year: "", callsign: callsign, isRestricted: isRestricted).operator
    }

    @Test(
        "name airlines and public services",
        arguments: [
            ("SOUTHWEST AIRLINES CO", "SWA1"), ("DELTA AIR LINES INC", "DAL5"), ("FEDERAL EXPRESS CORP", "FDX1"),
            ("RYANAIR DAC", "RYR12"), ("NETJETS SALES INC", "EJA123"), ("MOUNTAIN AIR CARGO INC", "MTN8123"),
            ("AIR METHODS HELICOPTERS", "N4AM"),
            ("CITY OF BURBANK", "N12BP"), ("COUNTY OF LOS ANGELES SHERIFF DEPT", "N950LA"),
            ("LAPD AIR SUPPORT DIVISION", "N665PD"), ("CALIFORNIA HIGHWAY PATROL", "N972HP"),
            ("DEPT OF HOMELAND SECURITY", "OMAHA1"), ("UNIVERSITY OF NORTH DAKOTA", "N512ND"), ("NASA", "NASA941"),
        ]
    )
    func disclosesPublicOperators(owner: String, callsign: ShortCode) {
        #expect(disclosedOperator(owner, callsign) == owner)
    }

    @Test(
        "never name private owners, or trustees behind whom there can be one",
        arguments: [
            ("SMITH JOHN R", "N172SP"), ("SKYLARK LLC", "N55XY"), ("SMITH FAMILY AVIATION LLC", "EJA5"),
            ("JOHN DOE MEDICAL CORP", "N55XY"),
            ("US BANK NA", "UPS1"), ("CITIBANK NA", "DAL5"), ("Bank of Utah Trustee", "FDX1"),
            ("WELLS FARGO TRUST CO NA TRUSTEE", "DAL5"),
            // Charity flights have a callsign like an airline.
            ("DOE JANE", "NGF123"), ("SINCLAIR ROBERT", "NGF123"), ("RYAN JOHN", "RYR12"),
        ]
    )
    func protectsPrivateOwners(owner: String, callsign: ShortCode) {
        #expect(disclosedOperator(owner, callsign).isEmpty)
    }

    @Test("do not name an operator who has objected")
    func respectsObjections() {
        #expect(disclosedOperator("SOUTHWEST AIRLINES CO", "SWA1", isRestricted: true).isEmpty)
    }

    @Test(
        "contain names in capital letters, without parentheses and unusual characters",
        arguments: [
            ("BOEING 737-700", "BOEING 737-700"), ("CESSNA 172S (SKYHAWK)", "CESSNA 172S"),
            ("  \u{C6}r\u{F8}/Two, inc.  ", "R /TWO, INC."), ("A\u{0}B\nC", "A B C"), ("(ALL)", ""), ("", ""),
            (String(repeating: "A", count: 40), String(repeating: "A", count: 28)),
            ("LOS ANGELES (CITY OF) POLICE", "LOS ANGELES POLICE"), ("british airways", "BRITISH AIRWAYS"),
        ]
    )
    func normalizesNames(name: String, expected: String) {
        #expect(AircraftDetails.normalized(name, maximumLength: 28) == expected)
    }
}
