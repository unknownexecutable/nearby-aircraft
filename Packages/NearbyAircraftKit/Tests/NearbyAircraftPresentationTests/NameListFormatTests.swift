import Testing

@testable import NearbyAircraftPresentation

@Suite("List of names")
struct NameListFormatTests {
    @Test(
        "is read in every way in which people type it",
        arguments: [
            ("UAL, DLH", ["UAL", "DLH"]), ("ual,dlh", ["UAL", "DLH"]), (" b73* ,, a388 ,", ["B73*", "A388"]), ("", []),
            (" , ", []),
        ]
    )
    func parses(text: String, names: [String]) {
        #expect(NameListFormat().parseStrategy.parse(text) == names)
    }

    @Test("is written with commas")
    func formats() { #expect(NameListFormat().format(["UAL", "DLH"]) == "UAL, DLH") }
}
