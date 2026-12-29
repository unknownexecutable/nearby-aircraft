import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

@Suite("Question for the closest aircraft", .onSimulatedPhone)
struct ClosestAircraftQuestionTests {
    private let phone: SimulatedPhone

    init() throws { phone = try SimulatedPhone() }

    private struct Unexpected: Error { let answer: AppModel.ClosestAircraftAnswer }

    @Test("is answered while the app is not open")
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

    @Test("needs no requests while the app is open")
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

    @Test("is answered with the last known location if the device cannot determine the current one")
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

    @Test("has an honest answer if there is no location, no connection or no aircraft")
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
}
