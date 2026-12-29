import Testing

@testable import NearbyAircraftCore

/// The threshold is at the center, and an aircraft lands to the east.
@Suite("Approach")
struct ApproachTests {
    private func runway(
        length: NauticalMiles = 2,
        rank: Int = 0,
        hasScheduledService: Bool = true,
        x: NauticalMiles = 0,
        y: NauticalMiles = 0,
        name: String = "SFO 9"
    ) -> Runway {
        Runway(
            threshold: LocalPoint(x: x, y: y),
            heading: 90,
            length: length,
            elevation: 1000,
            airportRank: rank,
            hasScheduledService: hasScheduledService,
            name: name
        )
    }

    /// The approach of an aircraft that is ten miles before the runway and lined up with it, with some changes.
    private func approach(
        to runways: [Runway]? = nil,
        _ change: (inout MotionState) -> Void = { _ in }
    ) -> Approach? {
        var state = MotionState(
            position: LocalPoint(x: -10, y: 0),
            heading: 90,
            groundSpeed: 150,
            altitude: .feet(4000),
            verticalRate: -700,
            airframe: .narrowbody
        )
        change(&state)
        return Approach(of: state, among: runways ?? [runway()])
    }

    // MARK: Lined up

    @Test("is recognized if an aircraft is lined up, low enough and descending")
    func acceptsAlignedAircraft() {
        #expect(approach()?.phase == .linedUp)
        #expect(approach { $0.altitude = .feet(7400) }?.phase == .linedUp)
        #expect(
            approach { ($0.verticalRate, $0.selectedHeading) = (0, 88) } != nil,
            "The crew has selected the runway."
        )
        #expect(approach { ($0.verticalRate, $0.position.x) = (0, -3.9) } != nil, "It is close.")
        #expect(approach { $0.position.y = 0.44 }?.phase == .linedUp)
        #expect(approach { ($0.position.x, $0.altitude) = (-24.9, .feet(5000)) }?.phase == .linedUp)
    }

    @Test("is not assumed if the aircraft cannot or will not land there")
    func rejectsOthers() {
        #expect(approach { $0.altitude = .feet(7600) } == nil, "It is too high.")
        #expect(approach { $0.altitude = .feet(1900) } == nil, "It is too low.")
        #expect(approach { ($0.position.x, $0.altitude) = (-0.5, .feet(1600)) } != nil)
        #expect(approach { ($0.position.x, $0.altitude) = (-0.5, .feet(1700)) } == nil, "It cannot descend that fast.")
        #expect(approach { $0.altitude = .unknown } == nil)
        #expect(approach { $0.verticalRate = 400 } == nil)
        #expect(approach { $0.verticalRate = 0 } == nil, "It flies past the airport.")
        #expect(approach { $0.position.x = 1 } == nil, "It is beyond the threshold.")
        #expect(
            approach { ($0.position.x, $0.altitude) = (-25.1, .feet(5000)) } == nil,
            "Nobody can know that yet."
        )
        #expect(approach { $0.position.y = 0.46 } == nil, "It flies parallel to the runway.")
        #expect(approach { $0.heading = 270 } == nil)
        #expect(approach { $0.heading = nil } == nil)
        #expect(approach { $0.groundSpeed = 44 } == nil)
        #expect(approach { $0.airframe = .helicopter } == nil)
    }

    @Test(
        "leads to a runway that is long enough",
        arguments: [
            (.widebody, 1.15), (.fourEngineAirliner, 1.15), (.narrowbody, 0.8), (.businessJet, 0.72),
            (.propellerAirliner, 0.42),
        ] as [(Airframe, NauticalMiles)]
    )
    func requiresLength(airframe: Airframe, minimum: NauticalMiles) {
        #expect(approach(to: [runway(length: minimum)]) { $0.airframe = airframe } != nil)
        #expect(approach(to: [runway(length: minimum - 0.01)]) { $0.airframe = airframe } == nil)
    }

    @Test("leads light aircraft to any runway, but airliners only to airports with scheduled flights or a long runway")
    func distinguishesAirports() {
        let shortRunway = runway(length: 0.3, hasScheduledService: false)
        #expect(approach(to: [shortRunway]) { $0.airframe = .lightSingle } != nil)
        let longRunway = runway(length: 1.3, hasScheduledService: false)
        #expect(approach(to: [longRunway]) == nil)
        #expect(approach(to: [longRunway]) { $0.airframe = .businessJet } != nil)
        #expect(approach(to: [runway(length: 1.4, hasScheduledService: false)]) != nil, "A freighter")
    }

    @Test("leads to the closest of two parallel runways, unless the crew has selected the heading of another one")
    func choosesRunway() {
        let runways = [runway(y: 0.1, name: "SFO 9L"), runway(y: -0.1, name: "SFO 9R")]
        #expect(approach(to: runways) { $0.position.y = 0.03 }?.runway.name == "SFO 9L")
        #expect(approach(to: runways) { $0.position.y = -0.03 }?.runway.name == "SFO 9R")
        #expect(
            approach(to: [runway(rank: 1, name: "OAK 9"), runway(rank: 0, name: "SFO 9")])?.runway.name == "SFO 9",
            "The larger airport is more likely."
        )
    }

    @Test("is over above the runway, although another one begins further ahead")
    func recognizesTouchdown() {
        let runways = [runway(name: "SFO 9L"), runway(x: 0.6, y: -0.12, name: "SFO 9R")]
        #expect(approach(to: runways) { ($0.position.x, $0.altitude) = (-0.3, .feet(1100)) }?.runway.name == "SFO 9L")
        for x in [-0.15, 0, 0.3, 1.9] as [NauticalMiles] {
            #expect(approach(to: runways) { ($0.position.x, $0.altitude) = (x, .feet(1040)) } == nil, "at \(x) miles")
        }
        #expect(
            approach(to: runways) { ($0.position.x, $0.altitude) = (-0.15, .feet(1400)) }?.runway.name == "SFO 9R",
            "It is too high for the first one."
        )
    }

    // MARK: Intercepting

    @Test("is expected if an aircraft will soon cross the extended centerline, but not if it flies away from it")
    func expectsIntercept() {
        #expect(approach { ($0.position.y, $0.heading) = (2, 120) }?.phase == .intercepting)
        #expect(approach { ($0.position.y, $0.heading) = (2, 185) }?.phase == .intercepting, "On its base leg")
        #expect(approach { ($0.position.y, $0.heading) = (-2, 60) }?.phase == .intercepting)
        #expect(approach { ($0.position.y, $0.heading) = (2, 60) } == nil)
        #expect(approach { ($0.position.y, $0.heading) = (2, 195) } == nil, "It flies away from the airport.")
        #expect(approach { ($0.position.y, $0.heading) = (12, 170) } == nil, "It would take too long.")
        #expect(approach { ($0.position.x, $0.position.y, $0.heading) = (-4, 2, 120) } == nil, "It would be too late.")
        #expect(approach { ($0.position.x, $0.position.y, $0.heading) = (-15.1, 2, 150) } == nil, "It is too far away.")
    }

    @Test("is expected only from aircraft that descend or have selected the runway, and only at the main airports")
    func requiresIntention() {
        func approach(rank: Int = 0, _ change: @escaping (inout MotionState) -> Void) -> Approach? {
            self.approach(to: [runway(rank: rank)]) {
                ($0.position.y, $0.heading) = (2, 120)
                change(&$0)
            }
        }
        #expect(approach { $0.verticalRate = -200 } == nil)
        #expect(approach { ($0.verticalRate, $0.selectedHeading) = (0, 90) } != nil)
        #expect(approach { $0.altitude = .feet(6200) } == nil, "It is too high for a landing from here.")
        #expect(approach(rank: 2) { _ in } != nil)
        #expect(approach(rank: 3) { _ in } == nil)
    }

    // MARK: Turning

    /// A right turn with a radius of one mile that ends on the extended centerline.
    private func turningApproach(
        to runways: [Runway]? = nil,
        _ change: (inout MotionState) -> Void = { _ in }
    ) -> Approach? {
        approach(to: runways) {
            ($0.position.y, $0.heading, $0.turnRate) = (-1, 0, 150 / 3600 / radiansPerDegree)
            change(&$0)
        }
    }

    @Test("is recognized from a turn that ends on the extended centerline")
    func recognizesTurns() {
        #expect(turningApproach()?.phase == .turning)
        #expect(
            turningApproach { ($0.position.y, $0.heading, $0.turnRate) = (1, 180, -$0.turnRate) }?.phase == .turning
        )
        #expect(turningApproach { $0.position.y = -1.35 }?.phase == .turning)
        #expect(turningApproach { $0.position.y = -0.65 }?.phase == .turning)
        #expect(
            turningApproach { $0.selectedHeading = 60 }?.phase == .turning,
            "It will intercept the centerline then."
        )
    }

    @Test("is not assumed from a turn that ends elsewhere")
    func rejectsOtherTurns() {
        #expect(turningApproach { $0.position.y = -1.6 }?.phase != .turning)
        #expect(turningApproach { $0.position.y = 1 } == nil, "It turns away from the centerline.")
        #expect(turningApproach { $0.turnRate *= -1 }?.phase != .turning)
        #expect(
            turningApproach { ($0.position.y, $0.heading) = (-1.7, 310) } == nil,
            "The turn is too long to be sure."
        )
        #expect(turningApproach { ($0.position.x, $0.altitude) = (-2.05, .feet(2000)) }?.phase == .turning)
        #expect(
            turningApproach { ($0.position.x, $0.altitude) = (-1.95, .feet(2000)) }?.phase != .turning,
            "It ends too late."
        )
        #expect(turningApproach { $0.position.x = -20.1 } == nil)
        #expect(turningApproach { $0.verticalRate = 0 } == nil)
    }

    @Test("prefers the runway that a turn leads to")
    func prefersTurn() {
        let runways = [runway(y: 0), runway(rank: 1, y: -0.6, name: "OAK 9")]
        #expect(turningApproach(to: runways)?.runway.name == "SFO 9")
        #expect(turningApproach(to: runways) { $0.position.y = -1.6 }?.runway.name == "OAK 9")
    }
}
