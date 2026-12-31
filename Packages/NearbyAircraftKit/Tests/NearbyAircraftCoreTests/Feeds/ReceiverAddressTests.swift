import Foundation
import Testing

@testable import NearbyAircraftCore

@Suite("Address of a receiver")
struct ReceiverAddressTests {
    private func places(_ text: String) -> [String] { ReceiverAddress(text).listURLs.map(\.absoluteString) }

    @Test("leads to the places where the common software has its list")
    func knowsPlaces() {
        #expect(
            places("raspberrypi.local") == [
                "http://raspberrypi.local/tar1090/data/aircraft.json",
                "http://raspberrypi.local/skyaware/data/aircraft.json",
                "http://raspberrypi.local/dump1090-fa/data/aircraft.json",
                "http://raspberrypi.local/data/aircraft.json",
                "http://raspberrypi.local:8080/data/aircraft.json",
            ]
        )
        #expect(places(" 192.168.1.20 ").last == "http://192.168.1.20:8080/data/aircraft.json")
    }

    @Test("can contain a port, a folder or the page of the map")
    func usesDetails() {
        #expect(places("192.168.1.20:8078").count == 4)
        #expect(places("192.168.1.20:8078").first == "http://192.168.1.20:8078/tar1090/data/aircraft.json")
        for text in ["pi/tar1090", "http://pi/tar1090/", "http://pi/tar1090/index.html?icao=a12345#map"] {
            #expect(places(text) == ["http://pi/tar1090/data/aircraft.json"])
        }
        #expect(places("https://pi.local/adsb/aircraft.json?x=1") == ["https://pi.local/adsb/aircraft.json"])
    }

    @Test("can be nonsense", arguments: ["", "  ", "http://", "ftp://pi.local", ":80", "/tar1090"])
    func ignoresNonsense(text: String) { #expect(places(text).isEmpty) }
}
