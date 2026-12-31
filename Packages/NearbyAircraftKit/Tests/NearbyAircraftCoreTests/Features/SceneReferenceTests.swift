import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

@Suite("Features of a scene, compared with the reference data")
struct SceneReferenceTests {
    private struct ClosestAircraftReference: Decodable {
        struct Aircraft: Decodable {
            let address: AircraftAddress
            let position: LocalPoint
            let heading: Degrees?
            let groundSpeed: Knots
            let altitude: ReferenceAltitude
        }

        let aircraft: [Aircraft]
        /// The closest aircraft every 2.2 seconds.
        let closest: [AircraftAddress?]
    }

    @Test("agree on the closest aircraft, step by step")
    func closestAircraft() throws {
        let references: [ClosestAircraftReference] = try TestFiles.reference("closest-aircraft")
        for (index, reference) in references.enumerated() {
            let scene = SkyScene.test(
                reference.aircraft.map { aircraft in
                    let report = PositionReport.test(aircraft.address) {
                        $0.altitude = aircraft.altitude.altitude
                        $0.groundSpeed = aircraft.groundSpeed
                        $0.heading = aircraft.heading
                    }
                    return .test(report, from: aircraft.position)
                }
            )
            var closest: AircraftAddress?
            for (step, expected) in reference.closest.enumerated() {
                closest = scene.closestAircraft(at: Timestamp(seconds: Double(step) * 2.2), previous: closest)
                #expect(closest == expected, "case \(index), step \(step)")
            }
        }
    }

    private struct RarityReference: Decodable {
        let squawk: String?
        let isMilitary: Bool
        let callsign: ShortCode
        let type: ShortCode
        let rarity: String?
    }

    @Test("agree on the reasons why an aircraft is rare")
    func rarity() throws {
        let references: [RarityReference] = try TestFiles.reference("rarity")
        for reference in references {
            let report = PositionReport.test {
                ($0.squawk, $0.source) = (reference.squawk.flatMap { Squawk($0) }, .adsb)
                $0.isMilitary = reference.isMilitary
                $0.callsign = reference.callsign
                $0.type = reference.type
            }
            let rarity = Track(report).rarity(newTypes: ["B738"])
            #expect(rarity.map { "\($0)" } == reference.rarity, "\(reference)")
        }
    }

    private struct SkyPositionReference: Decodable {
        let position: LocalPoint
        let altitude: ReferenceAltitude
        let elevation: Degrees
        let soundDelay: Seconds
    }

    @Test("agree on the elevation and the delay of the sound")
    func skyPosition() throws {
        let references: [SkyPositionReference] = try TestFiles.reference("sky-positions")
        for reference in references {
            let point = TrajectoryPoint(
                position: reference.position,
                heading: 0,
                groundSpeed: 0,
                altitude: reference.altitude.altitude
            )
            let position = SkyPosition(of: point, observerAltitude: 0)
            // The expected values are rounded.
            #expect(abs(position.elevation - reference.elevation) <= 0.501, "\(reference)")
            // The widget does not know that sound is up to 13 percent slower in the cold air of high altitudes.
            let difference = position.soundDelay - reference.soundDelay
            let range = (-0.501 - 0.002 * reference.soundDelay)...(0.501 + 0.08 * reference.soundDelay)
            #expect(range.contains(difference), "\(reference)")
        }
    }
}

@Suite("Countdown")
struct CountdownTests {
    @Test("does not jump when a new scene predicts nearly the same time")
    func isStable() {
        struct Event: CountdownEvent, Equatable {
            let name: String
            let time: Timestamp

            func isSameEvent(as other: Event) -> Bool { name == other.name }
        }
        func event(_ name: String, _ seconds: Seconds) -> Event { Event(name: name, time: Timestamp(seconds: seconds)) }
        let previous = [event("a", 100), event("b", 200)]
        let new = [event("a", 102), event("b", 204), event("c", 300)]
        #expect(new.stabilized(by: previous) == [event("a", 100), event("b", 204), event("c", 300)])
    }

    @Test("begins again if another runway is predicted for a landing")
    func distinguishesRunways() {
        func landing(_ runway: String, _ address: AircraftAddress = .test) -> PredictedLanding {
            PredictedLanding(track: Track(.test(address)), runway: runway, time: .zero)
        }
        #expect(landing("SFO 28R").isSameEvent(as: landing("SFO 28R")))
        #expect(!landing("SFO 28R").isSameEvent(as: landing("SFO 28L")))
        #expect(!landing("SFO 28R").isSameEvent(as: landing("SFO 28R", AircraftAddress(rawValue: 2))))
    }
}
