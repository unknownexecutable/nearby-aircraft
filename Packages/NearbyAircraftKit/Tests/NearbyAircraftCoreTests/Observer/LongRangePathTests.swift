import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

@Suite("Long range path")
struct LongRangePathTests {
    private let observer = Coordinate.sanFrancisco

    /// An aircraft at 35,000 feet that flies 480 knots.
    private func track(
        at distance: NauticalMiles,
        to bearing: Degrees,
        heading: Degrees,
        _ change: (inout PositionReport) -> Void = { _ in }
    ) -> Track {
        // Along a great circle, so that the distance is exact far away as well.
        let (angle, direction) = (distance / 60 * radiansPerDegree, bearing * radiansPerDegree)
        let latitude = observer.latitude * radiansPerDegree
        let end = asin(sin(latitude) * cos(angle) + cos(latitude) * sin(angle) * cos(direction))
        let longitude = atan2(sin(direction) * sin(angle) * cos(latitude), cos(angle) - sin(latitude) * sin(end))
        let position = Coordinate(
            clampingLatitude: end / radiansPerDegree,
            longitude: observer.longitude + longitude / radiansPerDegree
        )
        return Track(
            .test(at: position) { report in
                (report.altitude, report.groundSpeed, report.heading) = (.feet(35_000), 480, compassDegrees(heading))
                change(&report)
            }
        )
    }

    private func firstView(of track: Track, to airport: ShortCode? = nil) -> (delay: Seconds, position: SkyPosition)? {
        let destination = airport.flatMap { Atlas.bundled.airport($0) }
        return LongRangePath(of: track, at: track.timestamp, to: destination, seenFrom: observer)?
            .firstView(observerAltitude: 0)
    }

    @Test("leads over the observer if the aircraft heads for them", arguments: [0, 60, 90, 200, 300] as [Degrees])
    func leadsToObserver(bearing: Degrees) throws {
        // At 10 degrees above the horizon, an aircraft at 35,000 feet is 32.7 miles away.
        let track = track(at: 132.7, to: bearing, heading: 0)
        let heading = track.position.bearing(to: observer)
        let view = try #require(firstView(of: self.track(at: 132.7, to: bearing, heading: heading)))
        #expect(abs(view.delay - 750) <= 10, "It flies 8 miles a minute.")
        #expect(abs(signedDegrees(view.position.azimuth - bearing)) < 3)
        #expect((10..<11).contains(view.position.elevation))
        #expect(firstView(of: self.track(at: 132.7, to: bearing, heading: heading + 60)) == nil)
    }

    @Test("ends after 15 minutes if the destination is unknown, and after 25 minutes otherwise")
    func ends() {
        #expect(firstView(of: track(at: 150, to: 180, heading: 0)) != nil)
        #expect(firstView(of: track(at: 180, to: 180, heading: 0)) == nil)
        // Seattle is far enough away.
        #expect(firstView(of: track(at: 180, to: 180, heading: 0), to: "KSEA") != nil)
        #expect(firstView(of: track(at: 240, to: 180, heading: 0), to: "KSEA") == nil)
    }

    @Test("is unknown for low and descending aircraft without a schedule")
    func isUnknown() {
        #expect(firstView(of: track(at: 100, to: 180, heading: 0) { $0.altitude = .feet(12_000) }) == nil)
        #expect(firstView(of: track(at: 100, to: 180, heading: 0) { $0.verticalRate = -1500 }) == nil)
        #expect(firstView(of: track(at: 100, to: 180, heading: 0) { $0.heading = nil }) == nil)
        #expect(firstView(of: track(at: 100, to: 180, heading: 0) { $0.altitude = .ground }) == nil)
    }

    @Test("turns to the destination when it is close, and is too low to be seen before it lands")
    func followsRoute() throws {
        // 70 miles in the south, and Oakland is only 10 miles away from the observer.
        let arrival = track(at: 70, to: 170, heading: 290)
        #expect(firstView(of: arrival) == nil)
        #expect(firstView(of: arrival, to: "KOAK") == nil)
        // Santa Rosa is 45 miles in the north.
        #expect(firstView(of: arrival, to: "KSTS") != nil)
    }

    @Test("only leads aircraft into view that were worth a look before")
    func agreesWithFilter() {
        var random = SeededGenerator(seed: 1)
        var (visibleCount, candidateCount) = (0, 0)
        for _ in 0..<5000 {
            let distance = Double.random(in: 0...250, using: &random)
            let (bearing, heading) = (
                Double.random(in: 0..<360, using: &random), Double.random(in: 0..<360, using: &random)
            )
            let track = track(at: distance, to: bearing, heading: heading) { report in
                report.altitude = .feet(.random(in: 5000...41_000, using: &random))
                report.groundSpeed = .random(in: 90...520, using: &random)
                report.verticalRate = [-1500, 0, 1800].randomElement(using: &random) ?? 0
            }
            let isCandidate = LongRangePath.canLead(track, to: observer)
            if isCandidate { candidateCount += 1 }
            guard let view = firstView(of: track) else { continue }
            visibleCount += 1
            #expect(isCandidate, "\(view)")
        }
        #expect(visibleCount > 300)
        #expect(candidateCount < 2 * visibleCount, "Every candidate can cost a request.")
    }

    @Test("rises with an aircraft that is still climbing")
    func climbs() throws {
        func view(verticalRate: FeetPerMinute) -> (delay: Seconds, position: SkyPosition)? {
            firstView(
                of: track(at: 100, to: 0, heading: 180) {
                    ($0.altitude, $0.verticalRate) = (.feet(19_000), verticalRate)
                }
            )
        }
        let (level, climbing) = (try #require(view(verticalRate: 0)), try #require(view(verticalRate: 2000)))
        #expect(climbing.delay < level.delay - 60)
    }

    @Test("sinks with an aircraft that has begun its descent to a destination behind the observer")
    func descends() throws {
        func view(verticalRate: FeetPerMinute) -> (delay: Seconds, position: SkyPosition)? {
            firstView(of: track(at: 100, to: 180, heading: 0) { $0.verticalRate = verticalRate }, to: "KSEA")
        }
        let (level, descending) = (try #require(view(verticalRate: 0)), try #require(view(verticalRate: -2000)))
        #expect(descending.delay > level.delay + 60)
        // It does not go below 3,000 feet that far away from its destination.
        #expect(view(verticalRate: -8000) != nil)
    }
}
