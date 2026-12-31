import Foundation
import NearbyAircraftCore
import NearbyAircraftTestKit

/// What a type usually does.
private struct FlightProfile {
    let type: ShortCode
    let category: ShortCode
    /// Empty for private aircraft.
    let airlines: [ShortCode]
    let altitude: Feet
    let groundSpeed: Knots

    init(_ type: ShortCode, _ category: ShortCode, _ airlines: [ShortCode], _ altitude: Feet, _ groundSpeed: Knots) {
        self.type = type
        self.category = category
        self.airlines = airlines
        self.altitude = altitude
        self.groundSpeed = groundSpeed
    }

    /// What often flies over California, the most common ones first.
    static let all = [
        FlightProfile("B738", "A3", ["UAL", "AAL", "ASA", "SWA"], 34_000, 450),
        FlightProfile("B38M", "A3", ["SWA", "UAL", "AAL"], 36_000, 455),
        FlightProfile("B737", "A3", ["SWA"], 37_000, 445),
        FlightProfile("A320", "A3", ["UAL", "JBU", "FFT"], 35_000, 448),
        FlightProfile("E75L", "A3", ["SKW"], 33_000, 430),
        FlightProfile("A321", "A3", ["AAL", "DAL"], 34_000, 452),
        FlightProfile("B739", "A3", ["UAL", "DAL", "ASA"], 35_000, 455),
        FlightProfile("A21N", "A3", ["ASA", "HAL", "AAL"], 36_000, 455),
        FlightProfile("A319", "A3", ["UAL"], 38_000, 445),
        FlightProfile("B752", "A4", ["DAL", "UAL", "UPS"], 37_000, 465),
        FlightProfile("B789", "A5", ["UAL", "AAL"], 38_000, 490),
        FlightProfile("B77W", "A5", ["UAL", "AAL"], 34_000, 492),
        FlightProfile("B763", "A5", ["UPS", "FDX", "DAL"], 35_000, 470),
        FlightProfile("A359", "A5", ["DAL"], 39_000, 488),
        FlightProfile("CRJ7", "A3", ["SKW"], 31_000, 420),
        FlightProfile("B772", "A5", ["UAL"], 35_000, 488),
        FlightProfile("A333", "A5", ["DAL"], 37_000, 475),
        FlightProfile("MD11", "A5", ["UPS"], 33_000, 485),
        FlightProfile("GLF6", "A3", [], 43_000, 488),
        FlightProfile("CL35", "A3", [], 41_000, 455),
        FlightProfile("C68A", "A2", [], 40_000, 440),
        FlightProfile("E55P", "A2", [], 39_000, 430),
        FlightProfile("PC12", "A1", [], 24_000, 260),
        FlightProfile("BE20", "A2", [], 25_000, 275),
        FlightProfile("C17", "A5", ["RCH"], 31_000, 440),
        FlightProfile("B744", "A5", ["GTI"], 36_000, 492),
        FlightProfile("SR22", "A1", [], 8500, 170),
        FlightProfile("C172", "A1", [], 3500, 108),
        FlightProfile("P28A", "A1", [], 4500, 112),
        FlightProfile("C182", "A1", [], 6500, 135),
        FlightProfile("DA40", "A1", [], 5500, 130),
    ]
    /// The airliners among them.
    static let airlinerCount = 18
}

extension SimulatedSky {
    /// Traffic around San Francisco, from half an hour before `start` to two hours after it. It is always the same for a seed.
    static func demo(at start: Date, seed: UInt64) throws -> SimulatedSky {
        var random = SeededGenerator(seed: seed)
        var aircraft = (0..<230).map { _ in passingAircraft(&random) }
        var arrivals = try ["SFO 28R", "SFO 28L"].map { try SimulatedAircraft.approaching($0, callsign: .empty) }
        for index in arrivals.indices {
            // Until they have landed.
            (arrivals[index].delay, arrivals[index].flightTime) = (85 * Double(index), -540...216)
        }
        var departure = try SimulatedAircraft.departing("SFO 1R", callsign: .empty)
        (departure.groundSpeed, departure.delay, departure.flightTime) = (230, 40, 0...420)
        for delay in stride(from: -1700, to: 7200, by: 170) as StrideTo<Seconds> {
            for var new in arrivals + [departure] {
                new.delay += delay
                let profile = FlightProfile.all[Int.random(in: 0..<FlightProfile.airlinerCount, using: &random)]
                aircraft.append(new.identified(as: profile, &random))
            }
        }
        for index in aircraft.indices {
            aircraft[index].address = AircraftAddress(rawValue: 0xA00001 + UInt32(index) * 1009)
        }
        return SimulatedSky(aircraft: aircraft + specialAircraft, start: start)
    }

    /// An aircraft that flies straight on and comes within 45 miles at some time.
    private static func passingAircraft(_ random: inout SeededGenerator) -> SimulatedAircraft {
        // The first types are more frequent.
        let index = Int(Double(FlightProfile.all.count) * pow(Double.random(in: 0..<1, using: &random), 1.4))
        let profile = FlightProfile.all[index]
        let heading = Double.random(in: 0..<360, using: &random)
        let distance = Double.random(in: -45...45, using: &random)
        let angle = (heading + 90) * .pi / 180
        var aircraft = SimulatedAircraft(
            address: .test,
            callsign: .empty,
            start: place(LocalPoint(x: distance * sin(angle), y: distance * cos(angle))),
            heading: heading,
            groundSpeed: profile.groundSpeed * .random(in: 0.94...1.05, using: &random),
            altitude: profile.altitude + 1000 * Double(Int.random(in: -2...2, using: &random))
        )
        aircraft.delay = .random(in: -1800...7200, using: &random)
        return aircraft.identified(as: profile, &random)
    }

    private static func place(_ point: LocalPoint) -> Coordinate {
        LocalProjection(center: .sanFrancisco).coordinate(of: point)
    }

    /// The flight that the user follows. It flies from Chicago to Honolulu, and comes into view after a quarter of an hour.
    static let followedFlight: ShortCode = "UAL219"

    /// A freighter that comes into view after nine minutes.
    private static let freighter = SimulatedAircraft(
        address: AircraftAddress(rawValue: 0xAC0004),
        callsign: "ADB3861",
        registration: "UR-82029",
        type: "A124",
        category: "A5",
        owner: "ANTONOV AIRLINES",
        start: place(LocalPoint(x: -20, y: 93)),
        heading: 166,
        groundSpeed: 430,
        altitude: 30_000
    )

    /// Lets a friend hand off the freighter.
    ///
    /// - Parameter date: The start of the demo.
    static func handoff(to recipient: FriendProfile.ID, at date: Date) -> Handoff {
        Handoff(
            id: UUID(),
            recipient: recipient,
            aircraft: freighter.address,
            name: freighter.callsign.string,
            type: freighter.type,
            viewDate: date + 563,
            azimuth: 352
        )
    }

    /// Two trainers that pass the user in formation, a helicopter that circles over the city, the freighter and the followed flight.
    private static var specialAircraft: [SimulatedAircraft] {
        let trainers = ["N911NA", "N955NA"].enumerated().map { index, name in
            SimulatedAircraft(
                address: AircraftAddress(rawValue: 0xAC0001 + UInt32(index)),
                callsign: ShortCode(name),
                registration: ShortCode(name),
                type: "T38",
                category: "A2",
                owner: "NASA",
                start: place(LocalPoint(x: -6 + 0.2 * Double(index), y: 9)),
                heading: 130,
                groundSpeed: 300,
                altitude: 15_000
            )
        }
        let helicopter = SimulatedAircraft(
            address: AircraftAddress(rawValue: 0xAC0003),
            callsign: "N510PD",
            registration: "N510PD",
            type: "AS50",
            category: "A7",
            owner: "POLICE DEPARTMENT",
            start: place(LocalPoint(x: 1.2, y: 0.6)),
            heading: 0,
            groundSpeed: 62,
            altitude: 900,
            turnRate: 3
        )
        let followed = SimulatedAircraft(
            address: AircraftAddress(rawValue: 0xAC0005),
            callsign: followedFlight,
            registration: "N29981",
            type: "B789",
            category: "A5",
            owner: "UNITED AIRLINES INC",
            start: place(LocalPoint(x: 127, y: 80)),
            heading: 243,
            groundSpeed: 480,
            altitude: 38_000
        )
        return trainers + [helicopter, freighter, followed]
    }
}

extension SimulatedAircraft {
    /// Gives the aircraft a type and a name.
    fileprivate func identified(as profile: FlightProfile, _ random: inout SeededGenerator) -> SimulatedAircraft {
        var aircraft = self
        let letters = "ABCDEFGHJKLMNPQRSTUVWXYZ"
        let suffix = String((0..<2).compactMap { _ in letters.randomElement(using: &random) })
        (aircraft.type, aircraft.category) = (profile.type, profile.category)
        aircraft.registration = ShortCode("N\(Int.random(in: 100...999, using: &random))\(suffix)")
        aircraft.callsign = aircraft.registration
        aircraft.owner = ""
        if let airline = profile.airlines.randomElement(using: &random) {
            aircraft.callsign = ShortCode("\(airline)\(Int.random(in: 11...2899, using: &random))")
            aircraft.owner = Atlas.bundled.airline(icao: airline)?.name.uppercased() ?? ""
        }
        aircraft.isMilitary = profile.airlines == ["RCH"]
        return aircraft
    }
}
