import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

@Suite("Track filter")
struct TrackFilterTests {
    private func matches(
        _ report: PositionReport = .test {
            $0.callsign = "SWA535"
            $0.registration = "N8541W"
            $0.type = "B738"
        },
        _ configure: (inout TrackFilter) -> Void
    ) -> Bool {
        var filter = TrackFilter()
        configure(&filter)
        return filter.matches(Track(report))
    }

    @Test("matches everything until a condition is set")
    func startsEmpty() {
        #expect(TrackFilter().isEmpty)
        #expect(matches { _ in })
    }

    @Test("by altitude includes both limits, and never matches an unknown altitude or an aircraft on the ground")
    func filtersAltitude() {
        func matches(_ altitude: Altitude, from minimum: Feet? = nil, to maximum: Feet? = nil) -> Bool {
            self.matches(.test { $0.altitude = altitude }) {
                ($0.minimumAltitude, $0.maximumAltitude) = (minimum, maximum)
            }
        }
        #expect(matches(.feet(9000), from: 9000, to: 9000))
        #expect(!matches(.feet(9000), from: 9001))
        #expect(matches(.feet(1500), to: 2000))
        #expect(!matches(.ground, to: 2000))
        #expect(!matches(.unknown, to: 2000))
    }

    @Test("by speed never matches an unknown speed")
    func filtersSpeed() {
        #expect(matches { $0.minimumSpeed = 400 })
        #expect(!matches { $0.minimumSpeed = 401 })
        #expect(matches { $0.maximumSpeed = 400 })
        #expect(!matches { $0.maximumSpeed = 399 })
        #expect(!matches(.test { $0.groundSpeed = 0 }) { $0.maximumSpeed = 100 })
        #expect(matches(.test { ($0.groundSpeed, $0.altitude) = (0, .ground) }) { $0.maximumSpeed = 100 })
    }

    @Test("by type, callsign and registration")
    func filtersNames() {
        #expect(matches { $0.types = ["A3*", "B73*"] })
        #expect(!matches { $0.types = ["A3*"] })
        #expect(matches { $0.names = ["SWA*"] })
        #expect(matches { $0.names = ["N8541W"] })
        #expect(!matches { $0.names = ["DAL*"] })
    }

    @Test("by airline looks at the callsign, but does not mistake a registration for one")
    func filtersAirlines() {
        #expect(matches { $0.airlines = ["DAL", "SWA"] })
        #expect(!matches { $0.airlines = ["DAL"] })
        #expect(!matches(.test { $0.callsign = "N12AB" }) { $0.airlines = ["N12"] })
    }

    @Test("by country of registration")
    func filtersCountries() {
        #expect(matches { $0.countries = ["US"] })
        #expect(!matches { $0.countries = ["DE", "GB"] })
        #expect(matches(.test(AircraftAddress(rawValue: 0x3C0001))) { $0.countries = ["DE", "GB"] })
        #expect(!matches(.test(AircraftAddress(rawValue: 1 << 24 | 0x3C0001))) { $0.countries = ["DE"] })
    }

    @Test(
        "by group",
        arguments: [
            ("B738", false, AircraftGroup.airliners), ("CRJ9", false, .airliners), ("E145", false, .airliners),
            ("B712", false, .airliners), ("RJ85", false, .airliners), ("AT76", false, .airliners),
            ("A124", false, .airliners), ("C130", false, .airliners), ("GLF6", false, .businessJets),
            ("C172", false, .lightAircraft), ("P32R", false, .lightAircraft), ("BE20", false, .lightAircraft),
            ("EC35", false, .helicopters), ("L39", false, .military), ("C130", true, .military),
            ("B738", true, .military),
            // Only air forces fly these. One of the providers does not know it for every aircraft.
            ("C17", false, .military), ("K35R", false, .military),
        ] as [(ShortCode, Bool, AircraftGroup)]
    )
    func filtersGroups(type: ShortCode, isMilitary: Bool, group: AircraftGroup) {
        let report = PositionReport.test {
            $0.type = type
            $0.isMilitary = isMilitary
        }
        #expect(matches(report) { $0.groups = [group] })
        #expect(!matches(report) { $0.groups = Set(AircraftGroup.allCases).subtracting([group]) })
    }

    @Test("combines all conditions")
    func combinesConditions() {
        let emergency = PositionReport.test { ($0.squawk, $0.source) = (.radioFailure, .adsb) }
        #expect(matches(emergency) { $0.isInDistress = true })
        #expect(!matches { $0.isInDistress = true })
        #expect(!matches(emergency) { ($0.isInDistress, $0.minimumSpeed) = (true, 500) })
    }

    @Test("can be stored")
    func isCodable() throws {
        var filter = TrackFilter()
        filter.groups = [.military, .helicopters]
        filter.maximumAltitude = 2000
        filter.airlines = ["SWA"]
        filter.types = ["B73*"]
        #expect(try JSONDecoder().decode(TrackFilter.self, from: JSONEncoder().encode(filter)) == filter)
    }
}

@Suite("Name pattern")
struct NamePatternTests {
    private func matches(_ pattern: String, _ name: ShortCode) -> Bool { NamePattern(pattern).matches(name) }

    @Test("without wildcards matches only the same name")
    func matchesExactly() {
        #expect(matches("b 738", "B738"))
        #expect(!matches("B738", "B738X"))
        #expect(!matches("B738", "B73"))
    }

    @Test("with an asterisk at the end matches every continuation")
    func matchesPrefix() {
        #expect(matches("B73*", "B738"))
        #expect(matches("B73*", "B73"))
        #expect(!matches("B73*", "B74S"))
        #expect(matches("*", "X"))
    }

    @Test("with a question mark matches any character")
    func matchesSingleCharacter() {
        #expect(matches("B?3?", "B738"))
        #expect(!matches("B?3?", "B748"))
    }

    @Test("never matches an empty name, and matches nothing if it is empty itself")
    func handlesEmptyText() {
        #expect(!matches("*", ""))
        #expect(!matches("", "B738"))
        #expect(!matches("", ""))
    }
}
