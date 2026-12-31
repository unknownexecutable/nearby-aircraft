import Foundation

/// Finds out what is going on in the sky at one moment.
struct EventDetector {
    private let aircraft: [ObservedAircraft]

    /// - Parameter aircraft: Those in the air, each only once.
    init(_ aircraft: [ObservedAircraft]) { self.aircraft = aircraft }

    var observations: [EventObservation] {
        let events = aircraft.flatMap(\.events)
        let circling = events.filter { $0.kind == .circling }
        return events.filter { $0.kind != .circling } + joined(circling) + formations + interferences
    }

    /// Several helicopters above the same place are one event.
    private func joined(_ observations: [EventObservation]) -> [EventObservation] {
        let pairs = observations.indices.flatMap { a in
            observations.indices[(a + 1)...].filter { observations[a].place.distance(to: observations[$0].place) < 2 }
                .map { (a, $0) }
        }
        return groups(of: observations.count, joinedBy: pairs).map { group in
            let members = group.map { observations[$0] }.sorted { $0.start < $1.start }
            return EventObservation(
                kind: .circling,
                aircraft: members.flatMap(\.aircraft),
                place: members.map(\.place).center,
                start: members[0].start
            )
        }
    }

    // MARK: Formations

    private var formations: [EventObservation] {
        // Those of airlines are only close to each other on parallel approaches.
        let candidates = aircraft.filter { !$0.track.airframe.isAirliner && $0.track.groundSpeed > 50 }
            .sorted { $0.track.position.latitude < $1.track.position.latitude }
        var pairs: [(Int, Int)] = []
        var starts: [Int: Timestamp] = [:]
        for (a, first) in candidates.enumerated() {
            for b in candidates.indices[(a + 1)...] {
                let second = candidates[b]
                guard (second.track.position.latitude - first.track.position.latitude) * 60 < 2.5 else { break }
                guard let start = first.startOfFormation(with: second) else { continue }
                pairs.append((a, b))
                for index in [a, b] { starts[index] = min(starts[index] ?? start, start) }
            }
        }
        return groups(of: candidates.count, joinedBy: pairs).filter { $0.count > 1 }.map { group in
            let tracks = group.map { candidates[$0].track }.sorted { $0.address < $1.address }
            return EventObservation(
                kind: .formation,
                aircraft: tracks,
                place: tracks.map(\.position).center,
                start: group.compactMap { starts[$0] }.min() ?? tracks[0].timestamp
            )
        }
    }

    // MARK: Interference

    /// A single aircraft can have a broken receiver. Where several lose the signal, somebody disturbs it.
    private var interferences: [EventObservation] {
        let affected = aircraft.compactMap { aircraft in
            aircraft.endOfSatelliteNavigation.map { (track: aircraft.track, start: $0) }
        }
        let pairs = affected.indices.flatMap { a in
            affected.indices[(a + 1)...].filter {
                affected[a].track.position.distance(to: affected[$0].track.position) < 60
            }.map { (a, $0) }
        }
        return groups(of: affected.count, joinedBy: pairs).filter { $0.count > 2 }.map { group in
            let members = group.map { affected[$0] }.sorted { $0.start < $1.start }
            return EventObservation(
                kind: .interference,
                aircraft: members.map(\.track),
                place: members.map(\.track.position).center,
                start: members[0].start
            )
        }
    }

    // MARK: Groups

    /// Returns the groups of indices that are connected by pairs, directly or through others.
    private func groups(of count: Int, joinedBy pairs: [(Int, Int)]) -> [[Int]] {
        var parents = Array(0..<count)
        func root(of index: Int) -> Int {
            var index = index
            while parents[index] != index { index = parents[index] }
            return index
        }
        for (a, b) in pairs { parents[root(of: b)] = root(of: a) }
        return Dictionary(grouping: 0..<count, by: root).sorted { $0.key < $1.key }.map(\.value)
    }
}

extension ObservedAircraft {
    /// When the aircraft has lost the signal of the satellites, if that was more than a minute ago.
    fileprivate var endOfSatelliteNavigation: Timestamp? {
        // Near the ground, buildings and hills are in the way.
        guard track.hasSatelliteNavigation == false, track.altitude.feet ?? 0 > 8000,
            let last = history.last(where: { $0.hasSatelliteNavigation == true }),
            track.timestamp - last.timestamp > 60
        else { return nil }
        return last.timestamp
    }

    /// Returns since when two aircraft have been flying side by side, or `nil` if they do not.
    fileprivate func startOfFormation(with other: ObservedAircraft) -> Timestamp? {
        let areMilitary = track.isMilitary && other.track.isMilitary
        // Fighters often keep a mile between them.
        let (maximumDistance, maximumClimb, duration): (NauticalMiles, Feet, Seconds) =
            areMilitary ? (2, 1500, 90) : (0.5, 500, 180)
        guard abs(track.groundSpeed - other.track.groundSpeed) < 40,
            let heading = track.heading, let otherHeading = other.track.heading,
            abs(signedDegrees(heading - otherHeading)) < 20
        else { return nil }

        let end = min(track.timestamp, other.track.timestamp)
        var start: Timestamp?
        var distances: [NauticalMiles] = []
        for age in stride(from: 0, through: 1800, by: 10) as StrideThrough<Seconds> {
            let time = end - age
            guard let a = position(at: time), let b = other.position(at: time),
                abs(a.altitude - b.altitude) < maximumClimb
            else { break }
            distances.append(a.coordinate.distance(to: b.coordinate))
            guard distances.reduce(0, +) / Double(distances.count) < maximumDistance,
                distances[distances.count - 1] < 2 * maximumDistance
            else { break }
            start = time
        }
        return start.flatMap { end - $0 >= duration ? $0 : nil }
    }
}
