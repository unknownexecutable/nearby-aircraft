import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

/// All aircraft start in the center of the plane.
@Suite("Trajectory")
struct TrajectoryTests {
    /// Predicts the flight of an airliner to the east at 10,000 feet, with some changes.
    private func trajectory(
        runways: [Runway] = [],
        duration: Seconds = Trajectory.defaultDuration,
        _ change: (inout MotionState) -> Void = { _ in }
    ) -> Trajectory {
        var state = MotionState(
            position: LocalPoint(x: 0, y: 0),
            heading: 90,
            groundSpeed: 240,
            altitude: .feet(10_000),
            airframe: .narrowbody
        )
        change(&state)
        return Trajectory(from: state, at: .zero, runways: runways, duration: duration)
    }

    private func point(of trajectory: Trajectory, after elapsed: Seconds) throws -> TrajectoryPoint {
        try #require(trajectory.point(at: Timestamp(seconds: elapsed)))
    }

    // MARK: Straight flight

    @Test("leads straight ahead at the same speed and altitude if nothing changes")
    func fliesStraight() throws {
        let trajectory = trajectory()
        let point = try point(of: trajectory, after: 60)
        #expect(abs(point.position.x - 4) < 1e-9)
        #expect(abs(point.position.y) < 1e-9)
        #expect((point.heading, point.groundSpeed) == (90, 240))
        #expect(point.altitude == .feet(10_000))
        #expect(trajectory.points.count == 241, "Eight minutes in steps of two seconds")
        #expect(trajectory.landing == nil)
    }

    @Test("moves an aircraft as fast at the edge of the plane as in its center")
    func correctsScale() throws {
        let projection = LocalProjection(center: .sanFrancisco)
        let position = Coordinate(clampingLatitude: 38.77, longitude: -122.42)
        let track = Track(.test(at: position) { $0.groundSpeed = 600 })
        let runways = RunwaySet(projection: projection, runways: [])
        let trajectory = try #require(track.trajectory(from: .zero, among: runways, magneticVariation: nil))
        let end = projection.coordinate(of: try point(of: trajectory, after: 60).position)
        #expect(abs(end.distance(to: position) - 10) < 0.01)
    }

    @Test(
        "consists of a single point if the aircraft does not move",
        arguments: [(nil, 300, .feet(5000)), (90, 300, .ground), (90, 19, .feet(5000))] as [(Degrees?, Knots, Altitude)]
    )
    func staysInPlace(heading: Degrees?, groundSpeed: Knots, altitude: Altitude) {
        let trajectory = trajectory { ($0.heading, $0.groundSpeed, $0.altitude) = (heading, groundSpeed, altitude) }
        #expect(trajectory.points.count == 1)
        #expect(trajectory.point(at: Timestamp(seconds: 100)) == trajectory.points[0])
        #expect(trajectory.overheadPasses(observerAltitude: 0).isEmpty)
        #expect(trajectory.landing == nil)
        let displayed = DisplayedPosition(position: LocalPoint(x: 1, y: 0), heading: 0)
        #expect(trajectory.blended(from: displayed).points == trajectory.points)
    }

    // MARK: Turns

    @Test("ends a turn at the selected heading", arguments: [(2, 150), (-2, 30), (2.5, 280), (-1.5, 260)])
    func turnsToSelectedHeading(turnRate: Double, selectedHeading: Degrees) {
        let trajectory = trajectory { ($0.turnRate, $0.selectedHeading) = (turnRate, selectedHeading) }
        let headings = trajectory.points.map(\.heading)
        #expect(abs(signedDegrees(headings[240] - selectedHeading)) < 0.3)
        #expect(headings == headings.sorted { turnRate > 0 ? $0 < $1 : $0 > $1 }, "It never turns back.")
        #expect(abs(headings[5] - 90 - 10 * turnRate) < 0.01, "Until shortly before the end, it turns as before.")
    }

    @Test("lets a turn fade if nobody knows where it ends")
    func fadesTurns() throws {
        let trajectory = trajectory { $0.turnRate = -2 }
        #expect(try abs(point(of: trajectory, after: 10).heading - (90 - 16.1)) < 0.1)
        #expect(try abs(point(of: trajectory, after: 60).heading - (90 - 41.1)) < 0.1)
        #expect(try abs(point(of: trajectory, after: 300).heading - (90 - 42)) < 0.5)
    }

    @Test("ignores the selected heading if the aircraft turns the other way")
    func ignoresOtherTurns() throws {
        let trajectory = trajectory { ($0.turnRate, $0.selectedHeading) = (2, 80) }
        #expect(try abs(point(of: trajectory, after: 300).heading - (90 + 42)) < 0.5)
    }

    @Test("is straight if the turn rate could be turbulence", arguments: [(240, 0.09), (60, 0.36), (480, 0.045)])
    func ignoresTurbulence(groundSpeed: Knots, turnRate: Double) throws {
        func heading(turnRate: Double) throws -> Degrees {
            let trajectory = trajectory { ($0.groundSpeed, $0.turnRate) = (groundSpeed, turnRate) }
            return try point(of: trajectory, after: 60).heading
        }
        #expect(try heading(turnRate: turnRate) == 90)
        #expect(try heading(turnRate: turnRate * 1.1) > 90)
    }

    @Test("contains no steeper turns than such an aircraft flies")
    func limitsBankAngle() throws {
        let airliner = trajectory { $0.turnRate = 9 }
        #expect(try abs(point(of: airliner, after: 2).heading - (90 + 5.02)) < 0.01, "30 degrees")
        let lightAircraft = trajectory { ($0.airframe, $0.turnRate) = (.lightSingle, -9) }
        #expect(try abs(point(of: lightAircraft, after: 2).heading - (90 - 8.69)) < 0.01, "45 degrees")
    }

    @Test("lets a helicopter in a tight turn circle")
    func circles() throws {
        func turn(rate: Double) throws -> Degrees {
            let trajectory = trajectory { ($0.airframe, $0.groundSpeed, $0.turnRate) = (.helicopter, 60, rate) }
            return try point(of: trajectory, after: 120).heading - 90
        }
        #expect(try abs(turn(rate: 6) - 720) < 0.01)
        #expect(try abs(turn(rate: -6) + 720) < 0.01)
        #expect(try turn(rate: 2.9) < 70, "It is only changing its course.")
    }

    // MARK: Altitude and speed

    @Test(
        "levels off at the selected altitude, also if the aircraft has almost arrived there",
        arguments: [(10_000, -200), (9990, -200), (10_016, 300), (8000, 1500)] as [(Feet, FeetPerMinute)]
    )
    func levelsOff(altitude: Feet, verticalRate: FeetPerMinute) throws {
        let trajectory = trajectory {
            ($0.altitude, $0.verticalRate, $0.selectedAltitude) = (.feet(altitude), verticalRate, 10_000)
        }
        #expect(try abs(#require(trajectory.points.last?.altitude.feet) - 10_000) < 1)
    }

    @Test("continues a climb or a descent that does not end at the selected altitude")
    func ignoresOtherSelectedAltitude() throws {
        let descent = trajectory { ($0.verticalRate, $0.selectedAltitude) = (-600, 14_000) }
        #expect(try point(of: descent, after: 120).altitude == .feet(8800))
        let climb = trajectory { $0.verticalRate = 1200 }
        let altitude = try #require(try point(of: climb, after: 120).altitude.feet)
        #expect((12_200..<12_400).contains(altitude), "In thinner air, it climbs more slowly.")
        #expect(try point(of: trajectory { $0.verticalRate = 100 }, after: 60).altitude == .feet(10_000))
    }

    @Test("holds the indicated airspeed in a climb, and the speed over the ground above 28,000 feet")
    func holdsAirspeed() throws {
        func speed(from altitude: Feet, _ verticalRate: FeetPerMinute) throws -> Knots {
            let trajectory = trajectory {
                ($0.altitude, $0.verticalRate, $0.groundSpeed) = (.feet(altitude), verticalRate, 400)
            }
            return try point(of: trajectory, after: 60).groundSpeed
        }
        #expect(try abs(speed(from: 18_000, 2000) - 413) < 1)
        #expect(try abs(speed(from: 20_000, -2000) - 387) < 1)
        #expect(try speed(from: 29_000, 1000) == 400)
    }

    @Test("lets a measured acceleration fade, apart from what the climb contributes")
    func fadesAcceleration() throws {
        #expect(try abs(point(of: trajectory { $0.acceleration = 1 }, after: 120).groundSpeed - 271) < 1)
        let climb = trajectory {
            ($0.altitude, $0.verticalRate, $0.groundSpeed, $0.acceleration) = (.feet(18_000), 2000, 400, 0.22)
        }
        #expect(try abs(point(of: climb, after: 60).groundSpeed - 413) < 1)
    }

    @Test("takes the speed limit below 10,000 feet into account")
    func knowsSpeedLimit() throws {
        func speed(_ altitude: Feet, _ verticalRate: FeetPerMinute, _ groundSpeed: Knots) throws -> Knots {
            let trajectory = trajectory {
                ($0.altitude, $0.verticalRate, $0.groundSpeed) = (.feet(altitude), verticalRate, groundSpeed)
            }
            return try point(of: trajectory, after: 60).groundSpeed
        }
        #expect(try speed(10_000, 1500, 290) > 310, "A climbing jet accelerates.")
        #expect(try speed(8000, 1500, 280) < 290)
        #expect(try speed(14_000, 1500, 310) < 320)
        #expect(try speed(10_500, -1000, 350) < 325, "A descending jet slows down.")
        #expect(try speed(10_500, -1000, 290) > 283)
    }

    @Test(
        "does not make an aircraft slower than for its landing",
        arguments: [(240, 130), (100, 100)] as [(Knots, Knots)]
    )
    func limitsDeceleration(groundSpeed: Knots, expected: Knots) throws {
        let trajectory = trajectory { ($0.groundSpeed, $0.acceleration) = (groundSpeed, -9) }
        #expect(try point(of: trajectory, after: 300).groundSpeed == expected)
    }

    @Test("changes the speed and the altitude evenly between two points")
    func interpolates() throws {
        let trajectory = trajectory {
            ($0.altitude, $0.verticalRate, $0.acceleration) = (.feet(8000), 2400, 1)
        }
        for elapsed in stride(from: 0.0, to: 100, by: 0.7) {
            let (point, next) = try (point(of: trajectory, after: elapsed), point(of: trajectory, after: elapsed + 0.7))
            #expect((0...1).contains(next.groundSpeed - point.groundSpeed), "after \(elapsed) seconds")
            let climb = try #require(next.altitude.feet) - #require(point.altitude.feet)
            #expect((0...29).contains(climb), "after \(elapsed) seconds")
        }
    }

    // MARK: Landing

    /// At sea level. Aircraft land to the east.
    private func runway(threshold: LocalPoint) -> Runway {
        Runway(
            threshold: threshold,
            heading: 90,
            length: 2,
            elevation: 0,
            airportRank: 0,
            hasScheduledService: true,
            name: "SFO 9"
        )
    }

    @Test("follows the extended centerline and the glide path, slows down and ends at the threshold")
    func lands() throws {
        let runway = runway(threshold: LocalPoint(x: 10, y: 0.3))
        let trajectory = trajectory(runways: [runway]) {
            ($0.groundSpeed, $0.altitude, $0.verticalRate) = (180, .feet(3000), -700)
        }
        let landing = try #require(trajectory.landing)
        #expect(landing.runway == runway)
        #expect((210...240).contains(landing.time.seconds))
        #expect(trajectory.point(at: landing.time) == nil)
        #expect(hypot(trajectory.end.position.x - 10, trajectory.end.position.y - 0.3) < 0.1)
        #expect((130...135).contains(trajectory.end.groundSpeed))
        for point in trajectory.points {
            let distance = 10 - point.position.x
            #expect(
                try abs(#require(point.altitude.feet) - 318 * distance) < 200,
                "\(distance) miles before the runway"
            )
            #expect(point.groundSpeed > 160 || distance < 7, "\(distance) miles before the runway")
            #expect(abs(point.position.y - 0.3) < 0.03 || distance > 2, "\(distance) miles before the runway")
        }
    }

    @Test("ignores small turns of an aircraft that is lined up with a runway")
    func ignoresCorrections() throws {
        let runways = [runway(threshold: LocalPoint(x: 8, y: 0))]
        func landing(turnRate: Double) throws -> TrajectoryPoint {
            let trajectory = trajectory(runways: runways) {
                ($0.groundSpeed, $0.altitude, $0.verticalRate) = (160, .feet(2500), -700)
                ($0.heading, $0.turnRate) = (91, turnRate)
            }
            #expect(trajectory.landing != nil)
            return trajectory.end
        }
        #expect(try landing(turnRate: 0.8) == landing(turnRate: 0))
    }

    @Test(
        "leads an aircraft that intercepts the approach onto the centerline",
        arguments: [(45, 5), (90, 3), (-60, -5), (-90, -3)] as [(Degrees, NauticalMiles)]
    )
    func intercepts(angle: Degrees, offset: NauticalMiles) throws {
        let runway = runway(threshold: LocalPoint(x: 14, y: -offset))
        let trajectory = trajectory(runways: [runway]) {
            ($0.heading, $0.groundSpeed) = (90 + angle, 180)
            ($0.altitude, $0.verticalRate) = (.feet(4000), -500)
        }
        #expect(trajectory.landing != nil)
        #expect(abs(trajectory.end.position.y + offset) < 0.02)
        let overshoot = trajectory.points.map { -offset - $0.position.y }.map { offset > 0 ? $0 : -$0 }.max()
        #expect(try #require(overshoot) < 0.15)
    }

    @Test(
        "leads a turn onto the final approach and lands, also if it crosses the centerline first",
        arguments: [nil, 60] as [Degrees?],
        [1.4, 1.1]
    )
    func turnsOntoApproach(selectedHeading: Degrees?, offset: NauticalMiles) {
        // The radius of the turn is 1.4 miles.
        let trajectory = trajectory(runways: [runway(threshold: LocalPoint(x: 12, y: offset))]) {
            ($0.heading, $0.groundSpeed, $0.turnRate) = (0, 180, 2)
            ($0.altitude, $0.verticalRate, $0.selectedHeading) = (.feet(3500), -500, selectedHeading)
        }
        #expect(trajectory.landing != nil)
        #expect(abs(trajectory.end.position.y - offset) < 0.02)
    }

    @Test("never lands beside the runway")
    func landsOnRunway() throws {
        // An airliner before Heathrow whose turn ends on the other side of the centerline.
        let runway = runway(threshold: LocalPoint(x: 17.7, y: -0.94))
        let trajectory = trajectory(runways: [runway]) {
            ($0.heading, $0.groundSpeed, $0.turnRate, $0.selectedHeading) = (175.5, 211, -2.58, 107.7)
            ($0.altitude, $0.verticalRate, $0.selectedAltitude) = (.feet(5300), -576, 4000)
        }
        #expect(trajectory.landing != nil)
        #expect(abs(trajectory.end.position.y + 0.94) < 0.02)
        #expect(try #require(trajectory.end.altitude.feet) < 200)
    }

    @Test("does not let an aircraft drop onto the glide path")
    func descendsSmoothly() throws {
        let trajectory = trajectory(runways: [runway(threshold: LocalPoint(x: 0.6, y: 0))]) {
            ($0.groundSpeed, $0.altitude, $0.verticalRate) = (100, .feet(500), -600)
            $0.airframe = .lightSingle
        }
        #expect(trajectory.landing != nil)
        let altitudes = try trajectory.points.map { try #require($0.altitude.feet) }
        for (altitude, next) in zip(altitudes, altitudes.dropFirst()) { #expect(altitude - next < 60) }
    }

    // MARK: Around the center

    @Test("tells when an aircraft passes high in the sky")
    func findsOverheadPasses() throws {
        func passes(_ altitude: Feet, y: NauticalMiles, observerAltitude: Feet = 0) -> [OverheadPass] {
            trajectory { ($0.position, $0.altitude) = (LocalPoint(x: -8.1, y: y), .feet(altitude)) }
                .overheadPasses(observerAltitude: observerAltitude)
        }
        let pass = try #require(passes(12_000, y: 2).first)
        #expect(abs(pass.time.seconds - 121.5) < 0.01)
        #expect(abs(pass.position.x) < 1e-3)
        #expect(pass.position.y == 2)
        #expect(passes(12_000, y: 2).count == 1)
        #expect(passes(12_000, y: 3.4).isEmpty, "Less than 30 degrees above the horizon")
        #expect(passes(12_000, y: 2, observerAltitude: 6000).isEmpty)
        #expect(!passes(1000, y: 1.1).isEmpty, "Low, but close")
        #expect(passes(1000, y: 1.3).isEmpty)
        #expect(passes(250, y: 0.5).isEmpty, "It is landing.")
        #expect(passes(40_000, y: 6.1).isEmpty)
    }

    @Test("tells how close an aircraft comes within some time")
    func findsClosestDistance() {
        let trajectory = trajectory { $0.position = LocalPoint(x: -8, y: 3) }
        #expect(abs(trajectory.closestDistance(within: 360) - 3) < 1e-9)
        #expect(abs(trajectory.closestDistance(within: 60) - 5) < 1e-9)
        let distance: NauticalMiles = hypot(8, 3)
        #expect(trajectory.closestDistance(within: 0) == distance)
    }

    // MARK: Correction

    @Test("leads smoothly from the displayed position to the new trajectory")
    func blends() throws {
        var random = SeededGenerator(seed: 1)
        for index in 0..<200 {
            let turnRate = Double.random(in: -2...2, using: &random)
            let expected = trajectory { $0.turnRate = turnRate }
            let displayed = DisplayedPosition(
                position: LocalPoint(
                    x: .random(in: -0.04...0.04, using: &random),
                    y: .random(in: -0.04...0.04, using: &random)
                ),
                heading: 90 + .random(in: -5...5, using: &random)
            )
            let blended = expected.blended(from: displayed)
            #expect(blended.points.count == expected.points.count)
            #expect(blended.points[0].position == displayed.position, "case \(index)")
            #expect(abs(blended.points[0].heading - displayed.heading) < 0.2, "case \(index)")
            #expect(blended.points[9...] == expected.points[9...], "It takes at most 18 seconds.")
            for (point, next) in zip(blended.points, blended.points.dropFirst()).prefix(9) {
                let speed = hypot(next.position.x - point.position.x, next.position.y - point.position.y) / 2 * 3600
                #expect((180...300).contains(speed), "case \(index)")
                #expect(abs(next.heading - point.heading) < 11, "case \(index)")
            }
        }
    }

    @Test("takes longer to correct a large gap, but jumps if the aircraft is too far away")
    func correctsGaps() {
        func correctedCount(gap: NauticalMiles) -> Int? {
            let expected = trajectory()
            let displayed = DisplayedPosition(position: LocalPoint(x: 0, y: gap), heading: 90)
            let blended = expected.blended(from: displayed)
            return blended.points.indices.first { blended.points[$0].position == expected.points[$0].position }
        }
        #expect(correctedCount(gap: 0.01) == 4)
        #expect(correctedCount(gap: 2) == 7)
        #expect(correctedCount(gap: 11.9) == 9)
        #expect(correctedCount(gap: 12.1) == 0)
    }

    @Test("continues from the displayed heading, also if that is beyond a full circle", arguments: [-630, 450, 1170])
    func doesNotSpin(heading: Degrees) {
        let displayed = DisplayedPosition(position: LocalPoint(x: 0.1, y: 0), heading: heading + 10)
        let trajectory = trajectory().blended(from: displayed)
        #expect(trajectory.points.allSatisfy { abs($0.heading - heading) < 30 })
    }
}
