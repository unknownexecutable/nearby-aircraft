/// Merges the scans of all feeds into one consistent set of tracks.
actor TrackStore {
    /// Can be read at any moment, even while a scan is being merged.
    nonisolated let snapshots = AsyncCurrentValue(TrackSnapshot.empty)
    nonisolated var snapshot: TrackSnapshot { snapshots.value }

    private var aircraft: [AircraftAddress: TrackedAircraft] = [:]
    /// The tracks that show the same aircraft as another one.
    private var duplicates: Set<AircraftAddress> = []
    private var revision = 0
    /// An empty scan of an area that had aircraft in it, waiting for confirmation by another provider.
    private var unconfirmedEmptyScan: TrafficScan?

    /// How long an aircraft is kept without a report, unless a scan of its area shows that it is gone. After that, nobody knows
    /// where it is.
    static let maximumTrackAge: Seconds = 480
    /// How long an aircraft is kept if only the scans of other providers do not contain it. If the user wants to save data, it
    /// can take 220 seconds until another provider is asked, and as long again until it is the turn of the first one.
    private static let maximumUnconfirmedAge: Seconds = 240

    func ingest(_ scan: TrafficScan) {
        revision += 1
        for report in scan.reports {
            if let index = aircraft.index(forKey: report.address) {
                aircraft.values[index].merge(report, from: scan.provider, revision: revision)
            } else {
                aircraft[report.address] = TrackedAircraft(report, from: scan.provider, revision: revision)
            }
        }
        removeOldTracks(after: scan)
        publish(at: scan.timestamp)
    }

    private func publish(at time: Timestamp) {
        updateDuplicates(at: time)
        var tracks = aircraft.mapValues(\.track)
        for address in duplicates { tracks[address] = nil }
        snapshots.send(TrackSnapshot(revision: revision, tracks: tracks))
    }

    /// The recent path of an aircraft with a point every ten seconds, oldest first.
    func history(of address: AircraftAddress) -> [HistoryPoint] { aircraft[address]?.history ?? [] }

    /// The aircraft that are received in the air at the moment, each only once.
    func airborneAircraft(at time: Timestamp) -> [ObservedAircraft] {
        observedAircraft.filter { $0.track.isCurrent(at: time) && !$0.track.altitude.isGround }
    }

    /// All aircraft, each only once.
    var observedAircraft: [ObservedAircraft] {
        aircraft.compactMap { address, aircraft in
            duplicates.contains(address) ? nil : ObservedAircraft(track: aircraft.track, history: aircraft.history)
        }
    }

    // MARK: Removing tracks

    /// Removes the aircraft that are too old. This is necessary when there are no scans, for example after a pause of the app.
    func removeExpiredTracks(at time: Timestamp) {
        let expired = aircraft.filter { time - $0.value.track.timestamp > Self.maximumTrackAge }
        guard !expired.isEmpty else { return }
        for address in expired.keys { aircraft[address] = nil }
        revision += 1
        publish(at: time)
    }

    private func removeOldTracks(after scan: TrafficScan) {
        let witnesses = witnesses(of: scan)
        let old = aircraft.filter { _, aircraft in
            let age = scan.timestamp - aircraft.track.timestamp
            // A scan can miss an aircraft for a moment.
            guard age > TrackedAircraft.maximumGap else { return false }
            if age > Self.maximumTrackAge { return true }
            // What only the receiver of the user has seen last has left its range.
            if scan.provider == nil { return aircraft.track.lastOwnReception == aircraft.track.timestamp }
            // A provider that has never reported the aircraft may have no receiver there.
            let isConfirmed = !aircraft.providers.isDisjoint(with: witnesses)
            guard !witnesses.isEmpty, isConfirmed || age > Self.maximumUnconfirmedAge else { return false }
            return scan.coverage?.contains(aircraft.track.position(at: scan.timestamp)) ?? false
        }
        for address in old.keys { aircraft[address] = nil }
    }

    /// Returns the providers that agree that aircraft are gone if a scan of their area does not contain them.
    ///
    /// Servers return empty lists when they have lost their receivers. An empty scan of an area that had aircraft in it a
    /// moment ago is therefore believed only once another provider agrees.
    private func witnesses(of scan: TrafficScan) -> Set<FeedProvider> {
        guard let provider = scan.provider, let coverage = scan.coverage else { return [] }
        let earlier = unconfirmedEmptyScan?.coverage == coverage ? unconfirmedEmptyScan : nil
        let lastSeen = scan.reports.isEmpty ? aircraft.values.count { coverage.contains($0.track.position) } : 0
        // A few aircraft can leave an area at the same time.
        guard lastSeen > 3 else {
            if earlier != nil { unconfirmedEmptyScan = nil }
            return [provider]
        }
        unconfirmedEmptyScan = scan
        guard let earlier, let other = earlier.provider, other != provider, scan.timestamp - earlier.timestamp < 600
        else { return [] }
        return [provider, other]
    }

    // MARK: Duplicates

    /// Finds tracks that show the same aircraft as another one.
    ///
    /// Ground stations rebroadcast aircraft under addresses they have made up. Such a track is a duplicate if an aircraft
    /// with a real address is within half a mile and 500 feet.
    private func updateDuplicates(at time: Timestamp) {
        let maximumDistance: NauticalMiles = 0.5
        /// Aircraft at another latitude need no comparison. Comparing thousands of them with each other would take too long.
        func band(at latitude: Degrees) -> Int { Int((latitude * 60 / maximumDistance).rounded(.down)) }

        duplicates = []
        var bands: [Int: [(track: Track, position: Coordinate, surroundings: BoundingBox)]] = [:]
        for (address, aircraft) in aircraft where address.isSynthetic {
            let position = aircraft.track.position(at: time)
            let surroundings = BoundingBox(around: position, radius: maximumDistance)
            for band in band(at: surroundings.south)...band(at: surroundings.north) {
                bands[band, default: []].append((aircraft.track, position, surroundings))
            }
        }
        guard !bands.isEmpty else { return }
        for (address, aircraft) in aircraft where !address.isSynthetic {
            let position = aircraft.track.position(at: time)
            for synthetic in bands[band(at: position.latitude)] ?? []
            where synthetic.surroundings.contains(position)
                && synthetic.position.distance(to: position) < maximumDistance
                && synthetic.track.altitude.isClose(to: aircraft.track.altitude)
            {
                duplicates.insert(synthetic.track.address)
            }
        }
    }
}

extension Altitude {
    fileprivate func isClose(to other: Altitude) -> Bool {
        guard let feet, let otherFeet = other.feet else { return true }
        return abs(feet - otherFeet) <= 500
    }
}
