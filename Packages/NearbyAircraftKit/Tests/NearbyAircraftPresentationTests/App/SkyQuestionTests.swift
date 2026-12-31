import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

@Suite("Questions about the sky", .onSimulatedPhone)
struct SkyQuestionTests {
    private let phone: SimulatedPhone

    init() throws { phone = try SimulatedPhone() }

    private struct Unexpected<Aircraft: Sendable>: Error { let answer: SkyAnswer<Aircraft> }

    @Test("are answered while the app is not open")
    func isAnsweredInBackground() throws {
        try phone.run { [phone] in
            let answer = await phone.app.findClosestAircraft()
            guard case .aircraft(let flight?, isLocationCurrent: true) = answer else {
                throw Unexpected(answer: answer)
            }
            let positions = phone.device.network.sky.positions(at: phone.date).filter { !$0.aircraft.isOnGround }
            let closest = positions.map { Coordinate.sanFrancisco.distance(to: $0.coordinate) }.min()
            #expect(abs(flight.distance - (try #require(closest))) < 0.5)
            #expect(try phone.device.areDatabasesClosed)
        }
    }

    @Test("need no requests while the app is open")
    func isAnsweredInForeground() throws {
        try phone.run { [phone] in
            phone.openApp()
            try await phone.wait(30)
            let count = phone.requestCount
            let answer = await phone.app.findClosestAircraft()
            guard case .aircraft(_?, isLocationCurrent: true) = answer else { throw Unexpected(answer: answer) }
            #expect(phone.requestCount == count)
        }
    }

    @Test("are not answered with an empty sky if the servers have not responded yet, even while the app is open")
    func waitsForServers() throws {
        try phone.run { [phone] in
            phone.openApp()
            try await phone.wait(30)
            phone.device.setPositionServers(.unreachable)
            // The engine calculates a scene for the new place at once.
            phone.location = .known(Coordinate(clampingLatitude: 40.7, longitude: -74))
            try await phone.wait(2)
            let answer = await phone.app.findClosestAircraft()
            guard case .noConnection = answer else { throw Unexpected(answer: answer) }
        }
    }

    @Test("are answered with the last known location if the device cannot determine the current one")
    func usesLastLocation() throws {
        try phone.run { [phone] in
            phone.location = .unknown
            let answer = await phone.app.findClosestAircraft()
            guard case .locationUnknown = answer else { throw Unexpected(answer: answer) }
            phone.location = .known(.sanFrancisco)
            _ = await phone.app.findClosestAircraft()
        }
        try phone.killApp()
        try phone.run { [phone] in
            phone.location = .unknown
            let answer = await phone.app.findClosestAircraft()
            guard case .aircraft(_?, isLocationCurrent: false) = answer else { throw Unexpected(answer: answer) }
        }
    }

    @Test("have an honest answer if there is no location, no connection or no aircraft")
    func isHonest() throws {
        try phone.run { [phone] in
            phone.device.setPositionServers(.unreachable)
            var answer = await phone.app.findClosestAircraft()
            guard case .noConnection = answer else { throw Unexpected(answer: answer) }

            phone.device.setPositionServers(.normal)
            phone.device.network.sky.aircraft = []
            try await phone.wait(1000)
            answer = await phone.app.findClosestAircraft()
            guard case .aircraft(nil, isLocationCurrent: true) = answer else { throw Unexpected(answer: answer) }

            phone.location = .denied
            answer = await phone.app.findClosestAircraft()
            guard case .locationDenied = answer else { throw Unexpected(answer: answer) }
        }
    }

    @Test("name the closest aircraft that flies, even if the user wants to see those on the ground as well")
    func ignoresParkedAircraft() throws {
        func aircraft(_ address: UInt32, at position: LocalPoint, isOnGround: Bool) -> SimulatedAircraft {
            SimulatedAircraft(
                address: AircraftAddress(rawValue: address),
                callsign: "UAL1",
                start: LocalProjection(center: .sanFrancisco).coordinate(of: position),
                heading: 0,
                groundSpeed: isOnGround ? 0 : 60,
                altitude: isOnGround ? 0 : 3000,
                turnRate: isOnGround ? 0 : 3,
                isOnGround: isOnGround
            )
        }
        let parked = aircraft(0xA00001, at: LocalPoint(x: 0, y: 1), isOnGround: true)
        let flying = aircraft(0xA00002, at: LocalPoint(x: 6, y: 0), isOnGround: false)
        phone.device.network.sky.aircraft = [parked, flying]
        try phone.run { [phone] in
            phone.app.settings.core.includesGroundTraffic = true
            var answer = await phone.app.findClosestAircraft()
            guard case .aircraft(let flight?, isLocationCurrent: true) = answer else {
                throw Unexpected(answer: answer)
            }
            #expect(flight.id == flying.address)
            #expect(phone.app.core.scene.value?.flights.count == 2)
            phone.device.network.sky.aircraft = [parked]
            try await phone.wait(1000)
            answer = await phone.app.findClosestAircraft()
            guard case .aircraft(nil, isLocationCurrent: true) = answer else { throw Unexpected(answer: answer) }
        }
    }

    @Test("find what the user has just heard")
    func findsHeardAircraft() throws {
        func airliner(_ address: UInt32, at position: LocalPoint) -> SimulatedAircraft {
            SimulatedAircraft(
                address: AircraftAddress(rawValue: address),
                callsign: "UAL1",
                start: LocalProjection(center: .sanFrancisco).coordinate(of: position),
                heading: 0,
                groundSpeed: 200,
                altitude: 3000,
                turnRate: 3
            )
        }
        let loud = airliner(0xA00001, at: LocalPoint(x: 0, y: 2))
        let distant = airliner(0xA00002, at: LocalPoint(x: 20, y: 0))
        phone.device.network.sky.aircraft = [distant, loud]
        try phone.run { [phone] in
            let answer = await phone.app.findHeardAircraft()
            guard case .aircraft(let heard?, isLocationCurrent: true) = answer else { throw Unexpected(answer: answer) }
            #expect(heard.id == loud.address)
            // Before the first report, it has probably flown straight on and was overhead.
            #expect((2...4).contains(heard.delay))
            let call = TrafficCall(for: heard)
            #expect(call.airline == "United Airlines")
            #expect(call.altitude == 3000)
            #expect(call.distance < 1)

            phone.device.network.sky.aircraft = [distant]
            try await phone.wait(1000)
            let silence = await phone.app.findHeardAircraft()
            guard case .aircraft(nil, isLocationCurrent: true) = silence else { throw Unexpected(answer: silence) }
            #expect(try phone.device.areDatabasesClosed)
        }
    }

    @Test("find what the camera sees, but only in the sky")
    func findsVisibleAircraft() throws {
        try phone.run { [phone] in
            #expect(await phone.app.findVisibleAircraft(labels: ["dog", "skyline"]).isEmpty)
            #expect(phone.requestCount == 0)
            let aircraft = await phone.app.findVisibleAircraft(labels: ["Blue sky", "airplane"])
            #expect(!aircraft.isEmpty)
            #expect(aircraft.filter { !$0.isInView }.isEmpty)
        }
    }

    @Test("are followed by what the user can do with the aircraft, without opening the app")
    func describesAircraft() throws {
        try phone.run { [phone] in
            let app = phone.app
            #expect(await app.nearbySummaries().isEmpty)
            _ = await app.findClosestAircraft()
            let summaries = await app.nearbySummaries()
            #expect(summaries.map(\.flight.distance) == summaries.map(\.flight.distance).sorted())
            let visible = try #require(summaries.first { $0.isInView && $0.type != nil })
            #expect(visible.sighting == nil)
            #expect(!visible.isSeen)

            let (sighting, senders) = try await app.recordSighting(of: visible.id)
            #expect(sighting.points > 0)
            #expect(senders == [])
            #expect(app.page == nil)
            let summary = try #require(await app.summary(of: visible.id))
            #expect(summary.sighting == sighting)
            #expect(summary.isSeen)
            #expect(await app.summary(of: .test) == nil)
            #expect(try phone.device.areDatabasesClosed)

            let hidden = try #require(summaries.first { !$0.isInView })
            await #expect(throws: AircraftNotInViewError.self) { try await app.recordSighting(of: hidden.id) }
        }
    }
}
