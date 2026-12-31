import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

@Suite("Introduction", .onSimulatedPhone)
struct IntroductionTests {
    /// A phone on which the user has just turned the radar on.
    @MainActor
    private func turnOn(_ phone: SimulatedPhone) throws {
        try phone.storage.setData(Data("false".utf8), for: .hasFinishedWelcome)
        phone.openApp()
        phone.app.finishWelcome()
    }

    @Test("lets the radar open before iOS asks for the location")
    func opensBeforeQuestion() throws {
        let phone = try SimulatedPhone()
        try phone.run {
            try turnOn(phone)
            try await phone.wait(TubeWarmth.openingDuration)
            #expect(!phone.hasAskedForLocation)
            try await phone.wait(1)
            #expect(phone.hasAskedForLocation)
            try await phone.expectOrderlyExit()
        }
    }

    @Test("leads from the first turn of the beam to an aircraft that the user can see, and on to the next one")
    func leadsToFirstAircraft() throws {
        let phone = try SimulatedPhone()
        try phone.run {
            try turnOn(phone)
            #expect(phone.app.introduction == .firstTurn)
            #expect(phone.app.foundAircraftCount(at: phone.app.clock.now) == nil)
            try await phone.wait(5)
            #expect(phone.app.introduction == .firstTurn)
            try await phone.wait(15)
            #expect(phone.app.introduction == .firstAircraft)
            let aircraft = try #require(phone.app.introducedAircraft)
            #expect(phone.app.isInView(aircraft, at: phone.app.clock.now))
            phone.app.continueIntroduction()
            #expect(phone.app.introduction == (phone.app.nextNewType == nil ? nil : .nextAircraft))
            phone.app.continueIntroduction()
            #expect(phone.app.introduction == nil)
            try await phone.expectOrderlyExit()
        }
    }

    @Test("counts the aircraft that the beam has met, and all of them after a turn")
    func countsAircraft() throws {
        let phone = try SimulatedPhone()
        try phone.run {
            try turnOn(phone)
            while phone.app.firstTurnStart == nil { try await phone.wait(0.5) }
            let start = try #require(phone.app.firstTurnStart)
            let counts = [0.0, 0.25, 0.5, 0.75, 1].compactMap {
                phone.app.foundAircraftCount(at: start + $0 * ScopeDisplay.turnDuration)
            }
            #expect(counts == counts.sorted())
            #expect(try #require(counts.first) < counts[4])
            #expect(counts[4] == phone.app.ownScene?.nearbyFlights(at: start + ScopeDisplay.turnDuration).count)
            try await phone.expectOrderlyExit()
        }
    }

    @Test("shows the first day after the card of the first aircraft")
    func showsFirstDay() throws {
        let phone = try SimulatedPhone()
        try phone.run {
            try turnOn(phone)
            try await phone.wait(20)
            let aircraft = try #require(phone.app.introducedAircraft)
            await phone.app.addSighting(of: aircraft)
            #expect(phone.app.introduction == .firstAircraft)
            let isCardShown = if case .sighting = phone.app.page { true } else { false }
            #expect(isCardShown)
            phone.show(nil)
            #expect(phone.app.introduction == .firstDay)
            try await phone.wait(5)
            #expect(phone.app.collection?.year.isTodayLit == true)
            try await phone.expectOrderlyExit()
        }
    }

    @Test("leaves the page to the radar if the user does not allow the location")
    func endsWithoutLocation() throws {
        let phone = try SimulatedPhone(location: .denied)
        try phone.run {
            try turnOn(phone)
            try await phone.wait(5)
            #expect(phone.app.introduction == nil)
            try await phone.expectOrderlyExit()
        }
    }

    @Test("can be left while the device does not find out where it is")
    func endsWithUnknownLocation() throws {
        let phone = try SimulatedPhone(location: .unknown)
        try phone.run {
            try turnOn(phone)
            try await phone.wait(60)
            #expect(phone.app.introduction == .firstTurn)
            #expect(phone.app.foundAircraftCount(at: phone.app.clock.now) == nil)
            phone.app.continueIntroduction()
            #expect(phone.app.introduction == nil)
            try await phone.expectOrderlyExit()
        }
    }

    @Test("ends if nothing flies there")
    func endsUnderEmptySky() throws {
        let phone = try SimulatedPhone(sky: SimulatedSky(count: 0, around: .sanFrancisco, radius: 60, seed: 3))
        try phone.run {
            try turnOn(phone)
            var steps: Set<AppModel.Introduction?> = []
            while phone.app.introduction != nil {
                steps.insert(phone.app.introduction)
                if phone.app.firstTurnStart != nil { #expect(phone.app.isSkyEmpty(at: phone.app.clock.now)) }
                try await phone.wait(0.5)
            }
            // There is no empty panel in place of the first aircraft.
            #expect(steps == [.firstTurn])
            try await phone.expectOrderlyExit()
        }
    }

    @Test("is only shown after the first launch")
    func isShownOnce() throws {
        let phone = try SimulatedPhone()
        try phone.run {
            phone.openApp()
            try await phone.wait(20)
            #expect(phone.app.introduction == nil)
            try await phone.expectOrderlyExit()
        }
    }
}

@Suite("Warmth of the tube")
struct TubeWarmthTests {
    private let start = Date(timeIntervalSinceReferenceDate: 0)

    @Test("rises while the user holds the switch, until the tube is warm")
    func warmsUp() {
        var tube = TubeWarmth()
        #expect(tube.warmth(at: start) == 0)
        tube.setHeated(true, at: start)
        #expect(abs(tube.warmth(at: start + TubeWarmth.warmUpDuration / 2) - 0.5) < 1e-9)
        #expect(tube.warmth(at: start + 10) == 1)
        #expect(tube.remainingDuration(at: start) == TubeWarmth.warmUpDuration)
    }

    @Test("sinks when the user lets go, and rises from there again")
    func coolsDown() {
        var tube = TubeWarmth()
        tube.setHeated(true, at: start)
        tube.setHeated(false, at: start + 0.8)
        #expect(abs(tube.warmth(at: start + 1) - 0.25) < 1e-9)
        tube.setHeated(true, at: start + 1)
        #expect(abs(tube.remainingDuration(at: start + 1) - 0.75 * TubeWarmth.warmUpDuration) < 1e-9)
        tube.setHeated(false, at: start + 1)
        #expect(tube.warmth(at: start + 5) == 0)
    }
}
