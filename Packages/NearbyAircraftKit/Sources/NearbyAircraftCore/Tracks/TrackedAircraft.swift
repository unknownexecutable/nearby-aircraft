import Foundation

/// A track with what is needed to judge and to use its next report.
struct TrackedAircraft: Sendable {
    private(set) var track: Track
    /// All that have ever reported the aircraft.
    private(set) var providers: Set<FeedProvider> = []
    /// Oldest first.
    private(set) var history: [HistoryPoint] = []

    /// The velocities in the last reports, newest first.
    private var samples: [Kinematics.Sample] = []
    /// A position too far away to be believed until a second one confirms it.
    private var unconfirmedPosition: (coordinate: Coordinate, timestamp: Timestamp)?

    /// Without a report for this long, an aircraft can be anywhere.
    static let maximumGap: Seconds = 70
    private static let historyInterval: Seconds = 10
    private static let historyDuration: Seconds = 1800

    /// - Parameter provider: `nil` for the receiver of the user.
    init(_ report: PositionReport, from provider: FeedProvider?, revision: Int) {
        track = Track(report, revision: revision)
        recordReception(of: report, by: provider)
        history = [HistoryPoint(track)]
        insertSample(report)
        track.kinematics = estimatedKinematics
    }

    /// - Parameter provider: `nil` for the receiver of the user.
    mutating func merge(_ report: PositionReport, from provider: FeedProvider?, revision: Int) {
        recordReception(of: report, by: provider)
        if report.timestamp > track.timestamp {
            switch assess(report) {
            case .plausible: break
            case .confirmedJump: samples = []
            case .implausible:
                unconfirmedPosition = (report.position, report.timestamp)
                return
            }
            unconfirmedPosition = nil
        }
        let report = track.corrected(report)
        track.merge(report)
        insertSample(report)
        track.kinematics = estimatedKinematics
        track.revision = revision
        updateHistory()
    }

    private mutating func recordReception(of report: PositionReport, by provider: FeedProvider?) {
        if let provider {
            providers.insert(provider)
        } else {
            track.lastOwnReception = max(report.timestamp, track.lastOwnReception ?? .distantPast)
        }
    }

    // MARK: Plausibility

    private enum Assessment {
        case plausible
        /// The aircraft cannot have flown there, but a second report agrees, or it has not been seen for a while.
        case confirmedJump
        case implausible
    }

    /// Decides whether to believe a new position.
    ///
    /// Jammed satellite signals and two aircraft with the same address can move an aircraft far away for a moment. Such a
    /// position is held back until another one confirms it.
    private func assess(_ report: PositionReport) -> Assessment {
        func canReach(from origin: Coordinate, in elapsed: Seconds, at speed: Knots) -> Bool {
            // More than twice the known speed allows for wind, acceleration and errors in the timestamps.
            origin.distance(to: report.position) <= 1 + 2.2 * max(speed, report.groundSpeed ?? 0, 100) * elapsed / 3600
        }
        let elapsed = report.timestamp - track.timestamp
        if canReach(from: track.position, in: elapsed, at: track.groundSpeed) { return .plausible }
        if elapsed >= Self.maximumGap { return .confirmedJump }
        if let earlier = unconfirmedPosition, report.timestamp > earlier.timestamp,
            canReach(from: earlier.coordinate, in: report.timestamp - earlier.timestamp, at: 0)
        {
            return .confirmedJump
        }
        return .implausible
    }

    // MARK: Kinematics

    /// Adds what a report tells about the velocity. If the report has arrived late, it still helps to estimate the turn rate.
    private mutating func insertSample(_ report: PositionReport) {
        // The last turn on the way to the runway says nothing about the flight.
        guard !track.altitude.isGround else { return samples.removeAll() }
        let index = samples.firstIndex { $0.timestamp <= report.timestamp } ?? samples.endIndex
        if index < samples.endIndex, samples[index].timestamp == report.timestamp { return }
        samples.insert(
            Kinematics.Sample(
                timestamp: report.timestamp,
                // The last known one would be too old here. The aircraft may have turned since then.
                heading: report.heading,
                groundSpeed: report.groundSpeed ?? track.groundSpeed,
                rollAngle: report.rollAngle
            ),
            at: index
        )
        if samples.count > 7 { samples.removeLast() }
    }

    private var estimatedKinematics: Kinematics? {
        guard let current = samples.first(where: { $0.heading != nil }), track.timestamp - current.timestamp < 15 else {
            return nil
        }
        let previous = sample(before: current)
        let kinematics = previous.flatMap { estimatedKinematics(from: $0, to: current) }
        guard let turnRate = current.turnRate else { return kinematics }
        guard var kinematics, let previous else { return Kinematics(turnRate: turnRate) }
        // The headings only tell how the aircraft has turned since the last report. The bank angle tells how it turns now, which
        // matters more the longer ago that was.
        let weight = min(1, (current.timestamp - previous.timestamp) / 10)
        kinematics.turnRate += weight * (turnRate - kinematics.turnRate)
        return kinematics
    }

    /// Only uses the headings and the speeds.
    private func estimatedKinematics(
        from previous: Kinematics.Sample,
        to current: Kinematics.Sample
    ) -> Kinematics? {
        let isHelicopter = track.airframe == .helicopter
        guard let kinematics = Kinematics(from: previous, to: current, isHelicopter: isHelicopter) else { return nil }
        guard let first = sample(before: previous),
            let earlier = Kinematics(from: first, to: previous, isHelicopter: isHelicopter)
        else { return kinematics }
        return kinematics.extrapolated(from: earlier, interval: current.timestamp - previous.timestamp)
    }

    /// Returns the sample about 5 seconds before another one.
    ///
    /// Headings are rounded and delayed. Over that time it hardly matters, and a turn is still recognized early.
    private func sample(before later: Kinematics.Sample) -> Kinematics.Sample? {
        func age(_ sample: Kinematics.Sample) -> Seconds { later.timestamp - sample.timestamp }
        return samples.lazy.filter { $0.heading != nil && (2.5...15).contains(age($0)) }
            .min { abs(age($0) - 5) < abs(age($1) - 5) } ?? samples.first { $0.heading != nil && age($0) > 0 }
    }

    // MARK: History

    private mutating func updateHistory() {
        if let last = history.last, track.timestamp - last.timestamp < Self.historyInterval { return }
        history.append(HistoryPoint(track))
        history.removeAll { track.timestamp - $0.timestamp > Self.historyDuration }
    }
}
