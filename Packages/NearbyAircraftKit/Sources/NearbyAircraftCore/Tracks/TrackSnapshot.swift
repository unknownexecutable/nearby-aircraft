/// All aircraft that are known at one moment.
package struct TrackSnapshot: Sendable {
    /// Increases with every change.
    let revision: Int
    package let tracks: [AircraftAddress: Track]

    static let empty = TrackSnapshot(revision: 0, tracks: [:])

    init(revision: Int, tracks: [AircraftAddress: Track]) {
        self.revision = revision
        self.tracks = tracks
    }

    /// Creates a snapshot of a single scan.
    package init(of reports: [PositionReport], revision: Int = 1) {
        let tracks = reports.map { ($0.address, Track($0, revision: revision)) }
        self.init(revision: revision, tracks: Dictionary(tracks) { $1 })
    }

    package subscript(address: AircraftAddress) -> Track? { tracks[address] }

    /// Returns the aircraft that are estimated to be inside a box, in no particular order.
    func tracks(in box: BoundingBox, at time: Timestamp) -> [Track] {
        tracks.values.filter { box.contains($0.position(at: time)) }
    }
}
