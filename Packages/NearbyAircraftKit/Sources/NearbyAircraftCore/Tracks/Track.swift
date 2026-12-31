import Foundation

/// Where an aircraft was when it was first seen in the air.
struct FirstSighting: Sendable {
    let timestamp: Timestamp
    let position: Coordinate
    let altitude: Feet
    let heading: Degrees?
}

/// Everything that is known about an aircraft, merged from the reports of all feeds.
public struct Track: Sendable, Identifiable {
    public let address: AircraftAddress
    /// Empty if unknown, like the other codes.
    public private(set) var callsign: ShortCode
    public private(set) var registration: ShortCode
    /// The ICAO type code, such as `B738`.
    public private(set) var type: ShortCode
    /// The ADS-B emitter category, such as `A3`.
    public private(set) var category: ShortCode
    package private(set) var airframe: Airframe
    package private(set) var isMilitary: Bool
    public private(set) var details: AircraftDetails?

    /// The last reported position. See ``position(at:)`` for the current one.
    public private(set) var position: Coordinate
    public private(set) var timestamp: Timestamp
    package private(set) var source: PositionSource
    private var isNavigationDegraded: Bool
    public private(set) var verticalRate: FeetPerMinute
    /// The turn rate and acceleration, estimated from consecutive reports. `nil` if there are too few of them.
    var kinematics: Kinematics?
    /// Since the aircraft was on the ground. `nil` while it is there.
    private(set) var firstSighting: FirstSighting?

    // Not every feed sends all of these values.
    private var lastAltitude = LastKnown<Altitude>()
    private var lastAltimeterError = LastKnown<Feet>()
    private var lastGroundSpeed = LastKnown<Knots>()
    private var lastHeading = LastKnown<Degrees>()
    private var lastSelectedAltitude = LastKnown<Feet>()
    private var lastSelectedHeading = LastKnown<Degrees>()
    private var lastSquawk = LastKnown<Squawk>()
    /// Since when the last code has been one for an emergency. `.distantPast` if it was so from the beginning, and `nil` if it is
    /// another one.
    private var distressStart: Timestamp?

    /// When the receiver of the user has last found the aircraft. `nil` if it never has.
    var lastOwnReception: Timestamp?
    /// The ``TrackSnapshot/revision`` in which the track last changed.
    var revision: Int

    init(_ report: PositionReport, revision: Int = 0) {
        self.revision = revision
        address = report.address
        callsign = report.callsign
        registration = report.registration
        type = report.type
        category = report.category
        airframe = Airframe(type: report.type, category: report.category, altitude: report.altitude)
        isMilitary = report.isMilitary || Atlas.bundled.isMilitary(report.type)
        details = report.details
        position = report.position
        timestamp = report.timestamp
        source = report.source
        isNavigationDegraded = report.isNavigationDegraded
        verticalRate = report.verticalRate
        updateLastKnownValues(from: report)
        updateFirstSighting()
    }

    public var id: AircraftAddress { address }

    /// The callsign, the registration or the address, whichever is known first.
    public var name: String {
        if !callsign.isEmpty { return callsign.string }
        return registration.isEmpty ? address.digits.uppercased() : registration.string
    }

    public var altitude: Altitude { lastAltitude.value ?? .unknown }
    /// How much higher the aircraft really is than its altimeter shows. In warm air, it can be 2,000 feet. 0 if it is unknown.
    var altimeterError: Feet { lastAltimeterError.value ?? 0 }
    public var groundSpeed: Knots { lastGroundSpeed.value ?? 0 }
    /// The true heading over the ground.
    public var heading: Degrees? { lastHeading.value }
    /// The altitude that is selected on the autopilot.
    public var selectedAltitude: Feet? { lastSelectedAltitude.value }
    /// The magnetic heading that is selected on the autopilot.
    public var selectedHeading: Degrees? { lastSelectedHeading.value }
    public var squawk: Squawk? { lastSquawk.value }
    /// Whether the crew has selected the code for an emergency, a hijacking or a failure of the radio.
    ///
    /// Crews sometimes pass such a code while they select another one, so it has to stay for a minute if the aircraft had another
    /// one before. If an aircraft does not send its position, several stations calculate it, and they receive wrong codes. For
    /// military aircraft, that happens more than twice per hour.
    public var isInDistress: Bool {
        guard source == .adsb, let distressStart else { return false }
        return lastSquawk.timestamp - distressStart >= 60
    }
    /// Of a common aircraft of this kind.
    package var wingspan: Feet { airframe.wingspan }

    /// Whether the aircraft determines its position with satellites. `nil` if that is unknown, because a ground station sends the
    /// position.
    var hasSatelliteNavigation: Bool? {
        switch source {
        case .adsb: !isNavigationDegraded
        case .mlat: false
        case .unknown, .adsr, .tisb, .adsc, .other: nil
        }
    }

    /// Whether the aircraft is still received. A scan can miss it for a moment.
    package func isCurrent(at time: Timestamp) -> Bool { time - timestamp < TrackedAircraft.maximumGap }

    /// Whether the user receives the aircraft with an antenna of their own.
    public func isReceivedByUser(at time: Timestamp) -> Bool {
        lastOwnReception.map { time - $0 < TrackedAircraft.maximumGap } ?? false
    }

    // MARK: Merging reports

    /// - Parameter report: Without the values that ``corrected(_:)`` removes.
    mutating func merge(_ report: PositionReport) {
        let isNewer = report.timestamp > timestamp
        if isNewer {
            position = report.position
            timestamp = report.timestamp
            isNavigationDegraded = report.isNavigationDegraded
            verticalRate = report.verticalRate
        }
        updateLastKnownValues(from: report)
        updateFirstSighting()

        // These do not change during a flight. An older report only fills in what is missing.
        if !report.callsign.isEmpty, isNewer || callsign.isEmpty { callsign = report.callsign }
        if !report.registration.isEmpty, isNewer || registration.isEmpty { registration = report.registration }
        if !report.type.isEmpty, isNewer || type.isEmpty { type = report.type }
        if !report.category.isEmpty, isNewer || category.isEmpty { category = report.category }
        if report.source != .unknown, isNewer || source == .unknown { source = report.source }
        if report.details != nil, isNewer || details == nil { details = report.details }
        isMilitary = isMilitary || report.isMilitary || Atlas.bundled.isMilitary(type)
        airframe = Airframe(type: type, category: category, altitude: altitude)
    }

    private mutating func updateLastKnownValues(from report: PositionReport) {
        let time = report.timestamp
        lastGroundSpeed.update(report.groundSpeed, at: time)
        lastAltitude.update(report.altitude == .unknown ? nil : report.altitude, at: time)
        let altimeterError = report.altitude.feet.flatMap { altitude in report.geometricAltitude.map { $0 - altitude } }
        lastAltimeterError.update(altimeterError, at: time)
        lastHeading.update(report.heading, at: time)
        lastSelectedAltitude.update(report.selectedAltitude, at: time)
        lastSelectedHeading.update(report.selectedHeading, at: time)
        let isFirstSquawk = lastSquawk.timestamp == .distantPast
        lastSquawk.update(report.squawk, at: time)
        if squawk?.isDistressSignal != true {
            distressStart = nil
        } else if distressStart == nil {
            distressStart = isFirstSquawk ? .distantPast : time
        }
    }

    private mutating func updateFirstSighting() {
        switch altitude {
        case .unknown: break
        case .ground: firstSighting = nil
        case .feet(let altitude):
            guard firstSighting == nil else { return }
            firstSighting = FirstSighting(
                timestamp: timestamp,
                position: position,
                altitude: altitude,
                heading: heading
            )
        }
    }

    // MARK: Mistakes in reports

    /// Returns the next report without a speed or an altitude that the aircraft cannot have.
    ///
    /// Several times per hour, a list for a large city contains such a value. Mostly it is gone in the next one.
    func corrected(_ report: PositionReport) -> PositionReport {
        var report = report
        if !hasPlausibleSpeed(report) { report.groundSpeed = nil }
        if !hasPlausibleAltitude(report) { report.altitude = .unknown }
        return report
    }

    private func hasPlausibleSpeed(_ report: PositionReport) -> Bool {
        guard let speed = report.groundSpeed, let lastSpeed = lastGroundSpeed.value else { return true }
        let elapsed = max(0, report.timestamp - timestamp)
        if abs(speed - lastSpeed) <= 40 + 4 * elapsed { return true }
        // Of two very different speeds, the one that fits the distance between the positions is right.
        guard elapsed > 0 else { return false }
        let averageSpeed = position.distance(to: report.position) / elapsed * 3600
        return abs(speed - averageSpeed) < abs(lastSpeed - averageSpeed)
    }

    private func hasPlausibleAltitude(_ report: PositionReport) -> Bool {
        guard let lastAltitude = lastAltitude.value?.feet else { return true }
        let elapsed = report.timestamp - self.lastAltitude.timestamp
        return switch report.altitude {
        case .unknown: true
        // Transponders of light aircraft take slow flight for the ground, such as when a student practices stalls. An aircraft
        // that has landed is on a runway or hardly moves.
        case .ground:
            elapsed > 20 || report.groundSpeed ?? 0 < 30
                || Atlas.bundled.hasRunway(at: report.position, within: 1000, below: lastAltitude)
        // Even a fighter does not climb faster. After a while, it is the last altitude that was wrong.
        case .feet(let altitude): abs(altitude - lastAltitude) < 500 + 500 * elapsed
        }
    }

    // MARK: Dead reckoning

    /// Returns how far the aircraft has moved since its last position if it has kept its speed.
    private func displacement(at time: Timestamp) -> (offset: LocalPoint, heading: Degrees?) {
        var offset = LocalPoint(x: 0, y: 0)
        guard let heading else { return (offset, nil) }
        let elapsed = time - timestamp
        func turn(after duration: Seconds) -> Degrees { kinematics?.turn(after: duration) ?? 0 }
        // Straight legs, each in the direction that the aircraft has in its middle, are close enough to the curve. They
        // become longer, because the turn fades.
        let legCount = 6.0
        for leg in stride(from: 0, to: legCount, by: 1) {
            let start = elapsed * (leg / legCount) * (leg / legCount)
            let end = elapsed * ((leg + 1) / legCount) * ((leg + 1) / legCount)
            let angle = (heading + turn(after: (start + end) / 2)) * radiansPerDegree
            let distance = groundSpeed * (end - start) / 3600
            offset.x += sin(angle) * distance
            offset.y += cos(angle) * distance
        }
        return (offset, heading + turn(after: elapsed))
    }

    /// Returns the estimated position. Without a heading, the aircraft stays where it was.
    public func position(at time: Timestamp) -> Coordinate {
        LocalProjection(center: position).coordinate(of: displacement(at: time).offset)
    }

    /// Predicts the path of the aircraft from now on. Returns `nil` if it has most likely landed.
    ///
    /// The last report can be minutes old, because at many airports nobody receives aircraft near the ground. The flight model
    /// begins there. If it began where a straight line leads, aircraft would fly on behind the runway.
    func trajectory(
        from time: Timestamp,
        among runways: RunwaySet,
        magneticVariation: Degrees?,
        duration: Seconds = Trajectory.defaultDuration
    ) -> Trajectory? {
        let start = min(time, timestamp)
        let state = motionState(at: start, on: runways.projection, magneticVariation: magneticVariation)
        return Trajectory(from: state, at: start, runways: runways.runways, duration: time - start + duration)
            .suffix(from: time)
    }

    /// Returns what the flight model starts from.
    ///
    /// - Parameter magneticVariation: How far magnetic north lies east of true north. If it is unknown, the selected heading
    ///   cannot be used.
    func motionState(at time: Timestamp, on projection: LocalProjection, magneticVariation: Degrees?) -> MotionState {
        let origin = projection.point(of: position)
        let eastScale = projection.eastScale(at: position.latitude)
        let (offset, heading) = displacement(at: time)
        var trueSelectedHeading: Degrees?
        // Helicopters often leave an old value in the autopilot.
        if let magneticVariation, let selectedHeading, airframe != .helicopter {
            trueSelectedHeading = compassDegrees(selectedHeading + magneticVariation)
        }
        return MotionState(
            position: LocalPoint(x: origin.x + offset.x * eastScale, y: origin.y + offset.y),
            eastScale: eastScale,
            heading: heading,
            groundSpeed: groundSpeed,
            altitude: altitude,
            verticalRate: verticalRate,
            turnRate: kinematics?.turnRate ?? 0,
            acceleration: kinematics?.acceleration,
            selectedAltitude: selectedAltitude,
            selectedHeading: trueSelectedHeading,
            airframe: airframe
        )
    }
}

extension Sequence<Track> {
    /// Returns when the last of the aircraft was received if that is long ago, or `nil` if the traffic is up to date.
    ///
    /// The wider surroundings are loaded once a minute, so 90 seconds without a new position are unusual.
    func outdatedReception(at time: Timestamp) -> Timestamp? {
        map(\.timestamp).max().flatMap { time - $0 > 90 ? $0 : nil }
    }
}

/// A value that is kept for a while when newer reports do not contain it.
struct LastKnown<Value: Sendable>: Sendable {
    /// With two feeds taking turns, a value has to survive until its feed is asked again.
    static var maximumAge: Seconds { 70 }

    private(set) var value: Value?
    /// When the value was reported.
    private(set) var timestamp = Timestamp.distantPast
    private var lastUpdate = Timestamp.distantPast

    /// - Parameters:
    ///   - newValue: The value in a report, or `nil` if there is none.
    ///   - time: The time of the report, which can be older than the last one.
    mutating func update(_ newValue: Value?, at time: Timestamp) {
        lastUpdate = max(lastUpdate, time)
        if let newValue, time > timestamp { (value, timestamp) = (newValue, time) }
        if lastUpdate - timestamp >= Self.maximumAge { value = nil }
    }
}
