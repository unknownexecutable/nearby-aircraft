extension Collection<Track> {
    /// How far magnetic north lies east of true north in the area of the aircraft, or `nil` if there are too few of them.
    ///
    /// In straight flight, the true heading over the ground and the magnetic heading on the autopilot differ by the variation
    /// and a little wind. The median of all aircraft counts, provided that at least five agree with it.
    package var magneticVariation: Degrees? {
        let differences = compactMap { track -> Degrees? in
            guard let heading = track.heading, let selectedHeading = track.selectedHeading, track.groundSpeed > 150,
                abs(track.kinematics?.turnRate ?? 0) < 0.3
            else { return nil }
            return signedDegrees(heading - selectedHeading)
        }.sorted()
        guard !differences.isEmpty else { return nil }
        let median = differences[differences.count / 2]
        return differences.count { abs($0 - median) < 9 } >= 5 ? median : nil
    }
}
