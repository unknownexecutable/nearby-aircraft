import Foundation

/// The JSON format of readsb, which adsb.lol, adsb.fi and most other community feeds use.
///
/// The feeds combine data from many programs, so a value that has the wrong type or cannot be right counts as missing.
struct ReadsbList<Aircraft: Decodable>: Decodable {
    /// When the server made the list, by its own clock.
    let now: Date?
    let aircraft: [Aircraft]

    private enum CodingKeys: String, CodingKey { case now, ac, aircraft }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        aircraft = try container.decode([Aircraft].self, forKey: container.contains(.ac) ? .ac : .aircraft)
        // Some servers send milliseconds, others seconds.
        now = container.number(.now, in: 1e9...1e14).map { Date(timeIntervalSince1970: $0 > 1e11 ? $0 / 1000 : $0) }
    }
}

/// Many aircraft send exactly 0 if no heading is selected.
private let selectedHeadingRange = 0.01...360.0

struct ReadsbAircraft: Decodable {
    let address: AircraftAddress?
    let callsign: ShortCode
    let registration: ShortCode
    let type: ShortCode
    let category: ShortCode
    let position: Coordinate?
    let positionAge: Seconds
    let source: PositionSource
    /// Vehicles and towers only have a simple transmitter.
    let hasTransponder: Bool
    let isNavigationDegraded: Bool
    let isOnGround: Bool
    let barometricAltitude: Feet?
    let geometricAltitude: Feet?
    let verticalRate: FeetPerMinute
    let groundSpeed: Knots?
    let heading: Degrees?
    let rollAngle: Degrees?
    let selectedAltitude: Feet?
    let selectedHeading: Degrees?
    let altimeterSetting: Double?
    let squawk: Squawk?
    let wind: (direction: Degrees, speed: Knots)?
    let isMilitary: Bool
    let details: AircraftDetails?

    private enum CodingKeys: String, CodingKey {
        case address = "hex"
        case callsign = "flight"
        case registration = "r"
        case type = "t"
        case category
        case latitude = "lat"
        case longitude = "lon"
        case positionAge = "seen_pos"
        case source = "type"
        case positionIntegrity = "nic"
        case positionAccuracy = "nac_p"
        case barometricAltitude = "alt_baro"
        case geometricAltitude = "alt_geom"
        case barometricRate = "baro_rate"
        case geometricRate = "geom_rate"
        case groundSpeed = "gs"
        case track
        /// If the aircraft does not send its course, the server calculates it from the positions.
        case calculatedTrack = "calc_track"
        case trueHeading = "true_heading"
        case rollAngle = "roll"
        case selectedAltitude = "nav_altitude_mcp"
        case selectedHeading = "nav_heading"
        case altimeterSetting = "nav_qnh"
        case squawk
        case windDirection = "wd"
        case windSpeed = "ws"
        case databaseFlags = "dbFlags"
        case model = "desc"
        case owner = "ownOp"
        case year
    }

    init(from decoder: any Decoder) throws {
        // An element that is not an object must not make the whole list useless.
        let container = try? decoder.container(keyedBy: CodingKeys.self)
        func number(_ key: CodingKeys, _ range: ClosedRange<Double>) -> Double? { container?.number(key, in: range) }
        func code(_ key: CodingKeys, _ length: Int) -> ShortCode {
            ShortCode(container?.text(key) ?? "").prefix(length)
        }

        address = container?.text(.address).flatMap { AircraftAddress($0) }
        registration = code(.registration, 8)
        callsign = Self.callsign(code(.callsign, 8), registration: registration)
        type = code(.type, 4)
        category = code(.category, 2)
        if let latitude = number(.latitude, -90...90), let longitude = number(.longitude, -180...180) {
            position = Coordinate(latitude: latitude, longitude: longitude)
        } else {
            position = nil
        }
        positionAge = max(0, number(.positionAge, -1e9...1e9) ?? 0)
        let sourceType = container?.text(.source)
        source = PositionSource(readsbType: sourceType)
        hasTransponder = sourceType?.hasSuffix("_nt") != true
        // Both categories go up to 11. From 6 on, the position is right within 0.6 miles.
        isNavigationDegraded = [.positionIntegrity, .positionAccuracy].contains { number($0, 0...11) ?? 11 < 6 }

        // The altitude is a number or the word "ground".
        isOnGround = container?.text(.barometricAltitude) == "ground"
        barometricAltitude = number(.barometricAltitude, -2000...150_000)
        geometricAltitude = number(.geometricAltitude, -2000...150_000)
        let rate = number(.barometricRate, -40_000...40_000) ?? number(.geometricRate, -40_000...40_000)
        verticalRate = isOnGround ? 0 : (rate ?? 0).rounded()
        groundSpeed = number(.groundSpeed, 0...2600)
        heading = number(.track, 0...360) ?? number(.calculatedTrack, 0...360) ?? number(.trueHeading, 0...360)
        rollAngle = number(.rollAngle, -60...60)
        selectedAltitude = number(.selectedAltitude, 0...99_000)
        selectedHeading = number(.selectedHeading, selectedHeadingRange)
        altimeterSetting = number(.altimeterSetting, 940...1060)

        // Some feeds send a number, which has lost its leading zeros.
        squawk =
            container?.text(.squawk).flatMap { Squawk($0) }
            ?? number(.squawk, 0...7777).flatMap { Int(exactly: $0) }.flatMap { Squawk(String(format: "%04d", $0)) }
        if let direction = number(.windDirection, 0...360), let speed = number(.windSpeed, 0...400) {
            wind = (direction, speed)
        } else {
            wind = nil
        }
        // 1 is military. 4 is a temporary address for privacy (PIA) and 8 the list of the FAA of aircraft whose display is
        // limited (LADD).
        let databaseFlags = Int(number(.databaseFlags, 0...1e6) ?? 0)
        isMilitary = databaseFlags & 1 != 0
        let (model, owner, year) = (container?.text(.model), container?.text(.owner), container?.text(.year))
        details =
            model ?? owner ?? year == nil
            ? nil
            : AircraftDetails(
                model: model ?? "",
                owner: owner ?? "",
                year: year ?? "",
                callsign: callsign,
                isRestricted: databaseFlags & (4 | 8) != 0
            )
    }
}

extension ReadsbAircraft {
    /// Whether the speed is a mistake. Only fighters are that fast, even in a strong jet stream.
    fileprivate var isTooFast: Bool {
        groundSpeed ?? 0 > 750 && Airframe(type: type, category: category, altitude: .unknown) != .fighter
    }

    /// Returns what a crew has entered. Until then, transponders send zeros, `@@@@@@@@` or the registration after a dot.
    ///
    /// Some crews of airlines enter only the flight number. It is less useful than the registration.
    private static func callsign(_ text: ShortCode, registration: ShortCode) -> ShortCode {
        let callsign = text.hasPrefix(".") ? text.dropFirst(1) : text
        let hasLetters = (0..<callsign.count).contains { callsign.isLetter(at: $0) }
        let hasNumber = callsign.string.contains { ("1"..."9").contains($0) }
        return hasLetters || registration.isEmpty && hasNumber ? callsign : .empty
    }
}

extension PositionSource {
    /// Such as `adsb_icao` or `tisb_other`. Only the part before the underscore matters.
    fileprivate init(readsbType type: String?) {
        self =
            switch type?.prefix(while: { $0 != "_" }) {
            case nil: .unknown
            case "adsb": .adsb
            case "adsr": .adsr
            case "tisb": .tisb
            case "adsc": .adsc
            case "mlat": .mlat
            default: .other
            }
    }
}

extension ReadsbList<ReadsbAircraft> {
    /// - Parameters:
    ///   - time: When the server made the list.
    ///   - area: The area of the query, if there was one.
    func reports(at time: Timestamp, around area: CoverageArea?) -> [PositionReport] {
        let located = aircraft.filter { aircraft in
            // The categories from C0 to C7 stand for vehicles on airports and for obstacles. Some of them send no category.
            let isVehicle = aircraft.category.hasPrefix("C") || aircraft.isOnGround && !aircraft.hasTransponder
            guard aircraft.position != nil, aircraft.address != nil, !isVehicle else { return false }
            // After a minute without a position, an aircraft can be anywhere within ten miles.
            return aircraft.positionAge <= 60
        }
        let pressure = LocalPressure(located, isSingleRegion: (area?.radius ?? .infinity) <= 150)
        return located.compactMap { aircraft in
            guard let address = aircraft.address, let position = aircraft.position else { return nil }
            var report = PositionReport(address: address, position: position, timestamp: time - aircraft.positionAge)
            report.callsign = aircraft.callsign
            report.registration = aircraft.registration
            report.type = aircraft.type
            report.category = aircraft.category
            report.source = aircraft.source
            report.isNavigationDegraded = aircraft.isNavigationDegraded
            report.altitude = pressure.altitude(of: aircraft)
            report.geometricAltitude = aircraft.geometricAltitude
            report.verticalRate = aircraft.verticalRate
            report.groundSpeed = aircraft.isTooFast ? nil : aircraft.groundSpeed
            report.heading = aircraft.heading
            report.rollAngle = aircraft.rollAngle
            report.selectedAltitude = aircraft.selectedAltitude
            report.selectedHeading = aircraft.selectedHeading
            report.squawk = aircraft.squawk
            report.wind = aircraft.wind
            report.isMilitary = aircraft.isMilitary
            report.details = aircraft.details
            return report
        }
    }
}

/// Converts pressure altitudes to altitudes above sea level.
///
/// Transponders always send the altitude for a standard pressure of 1013.25 hPa. In North America, crews set the local
/// pressure on their altimeters below 18,000 feet, so the result is the altitude that they see. Elsewhere they change to the
/// standard pressure lower, often between 3,000 and 7,000 feet, and above that their flight level differs from the result.
///
/// Aircraft that do not send their setting get the median of the others in the region.
private struct LocalPressure {
    private static let standard = 1013.25
    /// A setting that differs more from the others in the region is a mistake.
    private static let maximumDifference = 25.0
    private static let transitionAltitude: Feet = 18_000
    private static let feetPerHectopascal = 27.3

    private let isSingleRegion: Bool
    private var settings: [Int: Double] = [:]

    init(_ aircraft: [ReadsbAircraft], isSingleRegion: Bool) {
        self.isSingleRegion = isSingleRegion
        var all: [Int: [Double]] = [:]
        for aircraft in aircraft where !aircraft.isOnGround {
            guard let setting = Self.localSetting(of: aircraft),
                (aircraft.barometricAltitude ?? aircraft.geometricAltitude ?? 0) <= Self.transitionAltitude
            else { continue }
            all[region(of: aircraft), default: []].append(setting)
        }
        settings = all.mapValues { $0.sorted()[$0.count / 2] }
    }

    /// The standard pressure is what crews set above the transition altitude, so it says nothing about the weather.
    private static func localSetting(of aircraft: ReadsbAircraft) -> Double? {
        aircraft.altimeterSetting.flatMap { abs($0 - standard) > 0.5 ? $0 : nil }
    }

    /// Squares of two by two degrees, unless the whole list is about a small area.
    private func region(of aircraft: ReadsbAircraft) -> Int {
        guard !isSingleRegion, let position = aircraft.position else { return 0 }
        return Int((position.latitude + 90) / 2) * 200 + Int((position.longitude + 180) / 2)
    }

    func altitude(of aircraft: ReadsbAircraft) -> Altitude {
        if aircraft.isOnGround { return .ground }
        guard let altitude = aircraft.barometricAltitude, altitude < Self.transitionAltitude else {
            let altitude = aircraft.barometricAltitude ?? aircraft.geometricAltitude
            return altitude.map { .feet(max(0, $0.rounded())) } ?? .unknown
        }
        let usualSetting = settings[region(of: aircraft)] ?? Self.standard
        var setting = Self.localSetting(of: aircraft) ?? usualSetting
        if abs(setting - usualSetting) > Self.maximumDifference { setting = usualSetting }
        return .feet(max(0, (altitude + (setting - Self.standard) * Self.feetPerHectopascal).rounded()))
    }
}

/// The remaining values of an entry. They are only decoded for a query about a single aircraft.
struct ReadsbInstruments: Decodable {
    let readings: InstrumentReadings

    private enum CodingKeys: String, CodingKey {
        case ias, tas, mach, roll, wd, ws, oat, rc, sil, version, rssi, messages, emergency
        case trackRate = "track_rate"
        case magneticHeading = "mag_heading"
        case trueHeading = "true_heading"
        case barometricAltitude = "alt_baro"
        case geometricAltitude = "alt_geom"
        case barometricRate = "baro_rate"
        case geometricRate = "geom_rate"
        case selectedAltitude = "nav_altitude_mcp"
        case plannedAltitude = "nav_altitude_fms"
        case selectedHeading = "nav_heading"
        case altimeterSetting = "nav_qnh"
        case modes = "nav_modes"
        case positionAccuracy = "nac_p"
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func integer(_ key: CodingKeys, _ maximum: Double) -> Int? {
            container.number(key, in: 0...maximum).map { Int($0) }
        }

        var readings = InstrumentReadings()
        readings.indicatedAirspeed = container.number(.ias, in: 0...1500)
        readings.trueAirspeed = container.number(.tas, in: 0...2600)
        readings.mach = container.number(.mach, in: 0...4)
        readings.rollAngle = container.number(.roll, in: -180...180)
        readings.turnRate = container.number(.trackRate, in: -40...40)
        readings.magneticHeading = container.number(.magneticHeading, in: 0...360)
        readings.trueHeading = container.number(.trueHeading, in: 0...360)
        readings.windDirection = container.number(.wd, in: 0...360)
        readings.windSpeed = container.number(.ws, in: 0...400)
        readings.outsideAirTemperature = container.number(.oat, in: -100...70)
        readings.pressureAltitude = container.number(.barometricAltitude, in: -2000...150_000)
        readings.geometricAltitude = container.number(.geometricAltitude, in: -2000...150_000)
        readings.barometricRate = container.number(.barometricRate, in: -40_000...40_000)
        readings.geometricRate = container.number(.geometricRate, in: -40_000...40_000)
        readings.selectedAltitude = container.number(.selectedAltitude, in: 0...99_000)
        readings.plannedAltitude = container.number(.plannedAltitude, in: 0...99_000)
        readings.selectedHeading = container.number(.selectedHeading, in: selectedHeadingRange)
        readings.altimeterSetting = container.number(.altimeterSetting, in: 800...1100)
        let modes = try? container.decodeIfPresent([String].self, forKey: .modes)
        readings.autopilotModes = Set((modes ?? []).compactMap(InstrumentReadings.AutopilotMode.init))
        readings.emergency = container.text(.emergency).flatMap(InstrumentReadings.Emergency.init)
        // A radius of 0 means that it is unknown.
        readings.containmentRadius = container.number(.rc, in: 1...40_000).map { $0 * feetPerMeter }
        readings.positionAccuracy = integer(.positionAccuracy, 11)
        readings.sourceIntegrityLevel = integer(.sil, 3)
        readings.adsbVersion = integer(.version, 7)
        readings.signalStrength = container.number(.rssi, in: -60...0)
        readings.messageCount = integer(.messages, 1e12)
        self.readings = readings
    }
}

extension KeyedDecodingContainer {
    func text(_ key: Key) -> String? { try? decodeIfPresent(String.self, forKey: key) }

    func number(_ key: Key, in range: ClosedRange<Double>) -> Double? {
        guard let value = try? decodeIfPresent(Double.self, forKey: key), range.contains(value) else { return nil }
        return value
    }
}
