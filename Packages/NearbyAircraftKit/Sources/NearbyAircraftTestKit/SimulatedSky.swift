import Foundation
import NearbyAircraftCore

private let radiansPerDegree = Double.pi / 180

/// An aircraft that keeps its turn rate, and its vertical rate until it levels off at 0 or 45,000 feet.
package struct SimulatedAircraft: Sendable {
    package var address: AircraftAddress
    package var callsign: ShortCode
    package var registration: ShortCode
    package var type: ShortCode
    package var category: ShortCode
    /// Empty if it is unknown.
    package var owner: String
    package var start: Coordinate
    /// The heading at the start.
    package var heading: Degrees
    package var groundSpeed: Knots
    /// The altitude at the start, like the vertical rate.
    package var altitude: Feet
    package var verticalRate: FeetPerMinute
    /// Degrees per second, positive to the right.
    package var turnRate: Double
    /// The one on the autopilot, which is relative to magnetic north. `nil` if the aircraft does not send it.
    package var selectedHeading: Degrees?
    /// When it is at its start, in seconds after the other aircraft.
    package var delay: Seconds = 0
    /// When it flies, in seconds after it is at its start.
    package var flightTime: ClosedRange<Seconds> = -.infinity ... .infinity
    package var isOnGround: Bool
    package var isMilitary: Bool
    package var squawk: Squawk

    package init(
        address: AircraftAddress,
        callsign: ShortCode,
        registration: ShortCode = .empty,
        type: ShortCode = "B738",
        category: ShortCode = "A3",
        owner: String = "SOUTHWEST AIRLINES CO",
        start: Coordinate,
        heading: Degrees,
        groundSpeed: Knots,
        altitude: Feet,
        verticalRate: FeetPerMinute = 0,
        turnRate: Double = 0,
        isOnGround: Bool = false,
        isMilitary: Bool = false,
        squawk: Squawk = Squawk(rawValue: 0o2203)
    ) {
        self.address = address
        self.callsign = callsign
        self.registration = registration
        self.type = type
        self.category = category
        self.owner = owner
        self.start = start
        self.heading = heading
        self.groundSpeed = groundSpeed
        self.altitude = altitude
        self.verticalRate = verticalRate
        self.turnRate = turnRate
        self.isOnGround = isOnGround
        self.isMilitary = isMilitary
        self.squawk = squawk
    }

    package func position(after elapsed: Seconds) -> SimulatedSky.Position {
        let startAngle = heading * radiansPerDegree
        let endAngle = startAngle + turnRate * elapsed * radiansPerDegree
        let offset: LocalPoint
        if turnRate == 0 {
            let distance = groundSpeed * elapsed / 3600
            offset = LocalPoint(x: sin(startAngle) * distance, y: cos(startAngle) * distance)
        } else {
            let radius = groundSpeed / 3600 / (turnRate * radiansPerDegree)
            offset = LocalPoint(
                x: radius * (cos(startAngle) - cos(endAngle)),
                y: radius * (sin(endAngle) - sin(startAngle))
            )
        }
        let altitude = altitude + verticalRate * elapsed / 60
        let isLevel = isOnGround || !(0...45_000).contains(altitude)
        return SimulatedSky.Position(
            aircraft: self,
            coordinate: LocalProjection(center: start).coordinate(of: offset),
            altitude: isOnGround ? .ground : .feet(min(max(0, altitude), 45_000)),
            verticalRate: isLevel ? 0 : verticalRate,
            heading: compassDegrees(heading + turnRate * elapsed)
        )
    }
}

/// Air traffic whose true positions are known at any time.
package struct SimulatedSky: Sendable {
    package struct Position: Sendable {
        package let aircraft: SimulatedAircraft
        package let coordinate: Coordinate
        package let altitude: Altitude
        package let verticalRate: FeetPerMinute
        package let heading: Degrees
    }

    /// After this time, all aircraft return to their start, so that the sky never becomes empty.
    package static let period: Seconds = 600

    package var aircraft: [SimulatedAircraft]
    /// When the aircraft are at their start. `nil` if they return to it again and again.
    private let start: Date?

    package init(aircraft: [SimulatedAircraft], start: Date? = nil) {
        self.aircraft = aircraft
        self.start = start
    }

    /// Creates random traffic.
    package init(count: Int, around center: Coordinate, radius: NauticalMiles, seed: UInt64) {
        var random = SeededGenerator(seed: seed)
        let projection = LocalProjection(center: center)
        let aircraft = (0..<count).map { index in
            let distance = radius * Double.random(in: 0...1, using: &random).squareRoot()
            let angle = Double.random(in: 0...(2 * .pi), using: &random)
            let start = projection.coordinate(of: LocalPoint(x: distance * sin(angle), y: distance * cos(angle)))
            return Self.randomAircraft(index, at: start, &random)
        }
        self.init(aircraft: aircraft)
    }

    /// The ICAO type, the emitter category, and the usual altitude and speed.
    private static let profiles: [(type: ShortCode, category: ShortCode, altitude: Feet, groundSpeed: Knots)] = [
        ("B738", "A3", 34_000, 450), ("A320", "A3", 33_000, 445), ("A21N", "A3", 35_000, 455),
        ("B77W", "A5", 36_000, 490), ("A359", "A5", 39_000, 488), ("E75L", "A3", 28_000, 420),
        ("CRJ7", "A3", 26_000, 400), ("DH8D", "A3", 21_000, 330), ("C172", "A1", 3500, 105),
        ("SR22", "A1", 7500, 165), ("BE20", "A2", 23_000, 270), ("H60", "A7", 1200, 120),
        ("C17", "A5", 30_000, 430), ("GLF6", "A3", 43_000, 480), ("B744", "A5", 35_000, 485),
    ]

    private static func randomAircraft(
        _ index: Int,
        at start: Coordinate,
        _ random: inout SeededGenerator
    ) -> SimulatedAircraft {
        func isTrue(_ probability: Double) -> Bool { Double.random(in: 0...1, using: &random) < probability }
        func number(_ range: ClosedRange<Double>) -> Double { Double.random(in: range, using: &random) }

        let profile = profiles.randomElement(using: &random) ?? profiles[0]
        let airline = ["SWA", "UAL", "DAL", "ASA", "AAL", "SKW", "N", "RCH"][index % 8]
        let isOnGround = isTrue(0.06)
        return SimulatedAircraft(
            address: AircraftAddress(rawValue: UInt32(0x100000 + (index * 7919) % 0xE00000)),
            callsign: ShortCode("\(airline)\(100 + index % 8900)"),
            registration: ShortCode("N\(100 + index % 900)\(["AB", "CD", "WN", "UA"][index % 4])"),
            type: profile.type,
            category: profile.category,
            start: start,
            heading: number(0...360),
            groundSpeed: isOnGround ? number(0...15) : profile.groundSpeed * number(0.7...1.05),
            altitude: isTrue(0.35) ? number(1000...min(profile.altitude, 9000)) : profile.altitude * number(0.7...1),
            verticalRate: isTrue(0.4) ? number(-1800...1800) : 0,
            turnRate: isTrue(0.15) ? number(-2...2) : 0,
            isOnGround: isOnGround,
            isMilitary: profile.type == "C17" || isTrue(0.01),
            squawk: Squawk(rawValue: UInt16(index * 37 % 0o7000))
        )
    }

    package func positions(at date: Date) -> [Position] {
        var elapsed =
            start.map(date.timeIntervalSince)
            ?? date.timeIntervalSince1970.truncatingRemainder(dividingBy: Self.period)
        // The simulated day begins with a period, and the data of the first list can be a little older.
        if start == nil, elapsed > Self.period - 1 { elapsed = 0 }
        return aircraft.filter { $0.flightTime.contains(elapsed - $0.delay) }.map {
            $0.position(after: elapsed - $0.delay)
        }
    }

    package func positions(around center: Coordinate, radius: NauticalMiles, at date: Date) -> [Position] {
        positions(at: date).filter { center.distance(to: $0.coordinate) <= radius }
    }
}

extension SimulatedSky.Position {
    /// A report as if it came directly from a decoder.
    package func report(timestamp: Timestamp) -> PositionReport {
        var report = PositionReport(address: aircraft.address, position: coordinate, timestamp: timestamp)
        report.callsign = aircraft.callsign
        report.registration = aircraft.registration
        report.type = aircraft.type
        report.category = aircraft.category
        report.altitude = altitude
        report.verticalRate = verticalRate
        report.groundSpeed = aircraft.groundSpeed
        report.heading = heading
        report.squawk = aircraft.squawk
        report.isMilitary = aircraft.isMilitary
        return report
    }

    /// An entry of a list in the readsb format, with the fields that real feeds send.
    func readsbEntry() -> [String: JSON] {
        let track = JSON.number((heading * 100).rounded() / 100)
        let verticalRate = JSON.number((verticalRate / 64).rounded() * 64)
        var entry: [String: JSON] = [
            "hex": .string(aircraft.address.description), "type": "adsb_icao",
            "flight": .string(aircraft.callsign.string + "  "), "r": .string(aircraft.registration.string),
            "t": .string(aircraft.type.string), "category": .string(aircraft.category.string),
            "squawk": .string(aircraft.squawk.description), "lat": .number(coordinate.latitude),
            "lon": .number(coordinate.longitude), "seen_pos": 0.4,
            "gs": .number((aircraft.groundSpeed * 10).rounded() / 10), "track": track, "true_heading": track,
            "mag_heading": track, "nav_qnh": 1013.6,
            "nav_altitude_mcp": .number((aircraft.altitude / 1000).rounded() * 1000 + 992),
            "nav_modes": ["autopilot", "vnav", "lnav", "tcas"], "ias": 251, "tas": 421, "mach": 0.744, "wd": 291,
            "ws": 43, "oat": -40, "roll": 0.18, "track_rate": 0.03, "emergency": "none", "nic": 8, "rc": 186,
            "version": 2, "nac_p": 9, "sil": 3, "sil_type": "perhour", "mlat": [], "messages": 28_465, "rssi": -18.6,
            "desc": "BOEING 737-800", "year": "2014",
            "alt_baro": "ground",
        ]
        if aircraft.isMilitary { entry["dbFlags"] = 1 }
        if !aircraft.owner.isEmpty { entry["ownOp"] = .string(aircraft.owner) }
        if let heading = aircraft.selectedHeading { entry["nav_heading"] = .number(heading) }
        if let altitude = altitude.feet {
            entry["alt_baro"] = .number((altitude / 25).rounded() * 25)
            entry["alt_geom"] = .number((altitude + 150).rounded())
            entry["baro_rate"] = verticalRate
            entry["geom_rate"] = verticalRate
        }
        return entry
    }
}
