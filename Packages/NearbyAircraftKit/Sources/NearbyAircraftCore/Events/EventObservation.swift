/// An event as it is at one moment.
struct EventObservation: Sendable {
    let kind: SkyEvent.Kind
    let aircraft: [Track]
    let place: Coordinate
    let start: Timestamp
    /// Only of a missed approach.
    var runway: String?

    func includes(_ address: AircraftAddress) -> Bool { aircraft.contains { $0.address == address } }
}
