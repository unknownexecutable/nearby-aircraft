import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

@Suite("Sound")
struct SoundTests {
    private func sound(
        _ airframe: Airframe = .narrowbody,
        distance: NauticalMiles = 0,
        height: Feet,
        verticalRate: FeetPerMinute = 0
    ) -> ArrivingSound {
        ArrivingSound(of: airframe, distance: distance, height: height, altitude: height, verticalRate: verticalRate)
    }

    @Test("needs about five seconds for a mile, and more in the cold air of high altitudes")
    func knowsDelay() {
        #expect(abs(sound(distance: 1, height: 100).delay - 5.44) < 0.05)
        // 35,000 feet are 5.76 miles.
        #expect(abs(sound(height: 35_000).delay - 33.5) < 0.3)
        #expect(ArrivingSound.speed(at: 45_000) == ArrivingSound.speed(at: 36_089))
    }

    @Test("becomes quieter by 9 dB for twice the distance, and depends on the kind of aircraft and on its climb")
    func knowsLevel() {
        #expect(abs(sound(height: 1000).level - sound(height: 2000).level - 9) < 0.1)
        #expect(sound(.fighter, height: 5000).level > sound(.narrowbody, height: 5000).level + 20)
        #expect(sound(.lightSingle, height: 5000).level < sound(.narrowbody, height: 5000).level - 7)
        #expect(sound(height: 3000, verticalRate: 2000).level > sound(height: 3000).level)
        #expect(sound(height: 3000, verticalRate: -800).level < sound(height: 3000).level - 10, "The engines idle.")
        let descents = [Airframe.helicopter, .lightSingle].map { sound($0, height: 3000, verticalRate: -800).level }
        #expect(descents[0] == sound(.helicopter, height: 3000).level)
        #expect(descents[1] == sound(.lightSingle, height: 3000).level - 5)
        #expect((30...40).contains(sound(height: 35_000).level), "Hardly audible, even at night")
    }

    // MARK: What was that?

    private let observer = (location: Coordinate.sanFrancisco, altitude: 0.0)

    /// Returns an aircraft that flies north and passes the observer after a minute, 1,000 feet above and a mile beside them.
    private func observedAircraft(until end: Seconds, reportsFrom start: Seconds = 0) -> ObservedAircraft {
        let projection = LocalProjection(center: observer.location)
        let reports = stride(from: start, through: end, by: 10).map { time in
            let position = projection.coordinate(of: LocalPoint(x: 1, y: (time - 60) / 15))
            return PositionReport.test(at: position, after: time) {
                ($0.type, $0.altitude, $0.groundSpeed, $0.heading) = ("B738", .feet(1000), 240, 0)
            }
        }
        var aircraft = TrackedAircraft(reports[0], from: .adsbLol, revision: 0)
        for report in reports.dropFirst() { aircraft.merge(report, from: .adsbLol, revision: 0) }
        return ObservedAircraft(track: aircraft.track, history: aircraft.history)
    }

    @Test("was loudest some seconds after the aircraft was closest")
    func findsLoudestMoment() throws {
        let aircraft = observedAircraft(until: 120)
        let period = Timestamp(seconds: 30)...Timestamp(seconds: 120)
        let moment = try #require(aircraft.loudestMoment(in: period, for: observer))
        #expect(abs(moment.time.seconds - 65.5) < 2.5)
        #expect(abs(moment.delay - 5.5) < 0.3)
        #expect(abs(moment.position.x - 1) < 0.02 && abs(moment.position.y) < 0.15)
        #expect((55...62).contains(moment.level))
    }

    @Test("is also found if the app was opened after the aircraft had passed")
    func looksBackBeforeFirstReport() throws {
        let aircraft = observedAircraft(until: 110, reportsFrom: 100)
        let period = Timestamp(seconds: 20)...Timestamp(seconds: 110)
        let moment = try #require(aircraft.loudestMoment(in: period, for: observer))
        #expect(abs(moment.time.seconds - 65.5) < 2.5)
        #expect(abs(moment.position.x - 1) < 0.02)
    }

    @Test("is not mentioned if it was too quiet or too long ago")
    func ignoresQuietAircraft() {
        let aircraft = observedAircraft(until: 600)
        let period = Timestamp(seconds: 510)...Timestamp(seconds: 600)
        #expect(aircraft.loudestMoment(in: period, for: observer) == nil, "It is 30 miles away by now.")
    }

    @Test("names the loudest aircraft first")
    func sortsHeardAircraft() throws {
        let projection = LocalProjection(center: .sanFrancisco)
        func aircraft(_ address: UInt32, _ type: ShortCode, distance: NauticalMiles) -> SimulatedAircraft {
            SimulatedAircraft(
                address: AircraftAddress(rawValue: address),
                callsign: ShortCode("TEST\(address)"),
                type: type,
                category: .empty,
                start: projection.coordinate(of: LocalPoint(x: distance, y: -2)),
                heading: 0,
                groundSpeed: 200,
                altitude: 2500
            )
        }
        let sky = SimulatedSky(aircraft: [
            aircraft(1, "C172", distance: 1), aircraft(2, "B738", distance: 1.5), aircraft(3, "B738", distance: 12),
        ])
        let device = try TestDevice(sky: sky)
        let core = device.makeCore()
        #expect(try device.simulation.run { await core.heardAircraft() } == nil)
        try device.run(core) {
            try device.advance(by: 60)
            let heard = try #require(try device.simulation.run { await core.heardAircraft() })
            #expect(heard.map(\.track.name) == ["TEST2", "TEST1"])
        }
    }
}
