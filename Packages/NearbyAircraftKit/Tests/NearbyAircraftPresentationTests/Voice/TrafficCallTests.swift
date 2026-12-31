import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

@Suite("Traffic calls")
struct TrafficCallTests {
    @Test(
        "say the numbers of models in pairs",
        arguments: [
            ("7", "seven"), ("52", "fifty-two"), ("105", "one zero five"), ("535", "five thirty-five"),
            ("300", "three hundred"), ("1207", "twelve zero seven"), ("1000", "one thousand"),
            ("2300", "twenty-three hundred"),
        ]
    )
    func saysNumbers(digits: String, spoken: String) { #expect(SpokenNumber.text(digits) == spoken) }

    @Test(
        "say the names of types",
        arguments: [
            ("B738", "Boeing seven thirty-seven"), ("A21N", "Airbus A three twenty-one neo"),
            ("B38M", "Boeing seven thirty-seven Max eight"), ("B789", "Boeing seven eighty-seven Dreamliner"),
            ("CRJ9", "Bombardier C R J nine hundred"), ("B52", "Boeing B fifty-two Stratofortress"),
            ("GLF4", "Gulfstream four"), ("MD11", "McDonnell Douglas M D eleven"),
            ("C172", "Cessna one seventy-two Skyhawk"),
            ("H25C", "Hawker one thousand"), ("B36T", "Beechcraft thirty-six Bonanza"),
        ] as [(ShortCode, String)]
    )
    func saysTypes(type: ShortCode, spoken: String) throws {
        #expect(try #require(Atlas.bundled.aircraftType(type)).spokenName == spoken)
    }

    /// Returns what the app says about an aircraft 3 miles in the northeast that flies to the south.
    private func call(facing: Degrees?, _ change: (inout SimulatedAircraft) -> Void = { _ in }) throws -> TrafficCall {
        let place = LocalProjection(center: .sanFrancisco).coordinate(of: LocalPoint(x: 2.12, y: 2.12))
        var aircraft = SimulatedAircraft(
            address: .test,
            callsign: "SWA1207",
            type: "B738",
            start: place,
            heading: 178,
            groundSpeed: 160,
            altitude: 4500
        )
        change(&aircraft)
        let report = aircraft.position(after: 0).report(timestamp: .zero)
        let area = CoverageArea(center: .sanFrancisco, radius: 25)
        let scene = SkyScene(of: TrackSnapshot(of: [report]), in: area, at: .zero)
        return TrafficCall(for: try #require(scene.nearbyFlight(.test, at: .zero)), facing: facing)
    }

    @Test("tell what the aircraft is, and where to look")
    func tellsPlace() throws {
        #expect(try call(facing: 345).place == .clock(2))
        #expect(try call(facing: 45).place == .clock(12))
        #expect(try call(facing: 225).place == .clock(6))
        #expect(try call(facing: 0) { $0.start = .sanFrancisco }.place == .overhead)
        let call = try call(facing: nil)
        guard case .direction(let azimuth) = call.place else {
            Issue.record("Nobody knows where the user looks.")
            return
        }
        #expect(abs(azimuth - 45) < 0.5)
        #expect(call.type?.code == "B738")
        #expect(call.airline == "Southwest Airlines")
        #expect(abs(call.distance - 3) < 0.1)
        #expect(call.altitude == 4500)
        #expect(call.heading == 178)
    }

    @Test("leave out what is not known")
    func omitsUnknownValues() throws {
        let call = try call(facing: 0) { ($0.callsign, $0.type) = ("N123AB", .empty) }
        #expect(call.type == nil)
        #expect(call.airline == nil)
    }
}
