/// A location rounded to two decimals, which is about half a mile.
///
/// Queries only accept this type, so the exact location of the user cannot end up in a request by mistake.
struct CoarseCoordinate: Sendable, Hashable {
    let coordinate: Coordinate

    init(_ coordinate: Coordinate) { self.coordinate = coordinate.rounded(stepsPerDegree: 100) }
}
