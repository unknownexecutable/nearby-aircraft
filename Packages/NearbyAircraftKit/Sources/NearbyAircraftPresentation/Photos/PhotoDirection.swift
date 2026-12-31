import Foundation
import NearbyAircraftCapture
import NearbyAircraftCore

/// Where the camera looked when the user took a photo, and how much it saw.
struct PhotoDirection: Sendable {
    let azimuth: Degrees
    let elevation: Degrees
    /// Half of the angle along the longer edge of the photo.
    let fieldOfView: Degrees
    /// See ``DeviceAttitude/isMagnetic``.
    let isMagnetic: Bool

    /// The standard deviation of the compass in a phone.
    private static let compassError: Degrees = 10
    private static let maximumCandidateCount = 5

    init(azimuth: Degrees, elevation: Degrees, fieldOfView: Degrees, isMagnetic: Bool = false) {
        self.azimuth = azimuth
        self.elevation = elevation
        self.fieldOfView = fieldOfView
        self.isMagnetic = isMagnetic
    }

    init(_ attitude: DeviceAttitude, fieldOfView: Degrees) {
        let forward = attitude.forward
        self.init(
            azimuth: atan2(forward.x, forward.y) / radiansPerDegree,
            elevation: asin(forward.z.clamped(to: -1...1)) / radiansPerDegree,
            fieldOfView: fieldOfView,
            isMagnetic: attitude.isMagnetic
        )
    }

    /// Returns `nil` if the device did not know how the user held it.
    init?(_ details: LockedPicture.Details) {
        let rows = details.attitude
        guard rows.count == 3 else { return nil }
        // The direction does not depend on how the picture is turned.
        let attitude = DeviceAttitude(
            matrix: (rows[0], rows[1], rows[2]),
            orientation: .portrait,
            isCompassAccurate: true,
            isMagnetic: true
        )
        self.init(attitude, fieldOfView: details.fieldOfView)
    }

    /// Returns the aircraft that can be on the photo, the most likely one first.
    ///
    /// - Parameters:
    ///   - aimedAt: The one whose name the user has seen in the middle. Then it is always the first one.
    ///   - variation: How far magnetic north lies east of true north.
    ///
    /// In simulated photos of real traffic over Los Angeles, London and Chicago, with a compass that was wrong by 10 degrees, the
    /// first one was right in three of four cases without zoom and in nine of ten with it. The right one was among the first three
    /// in at least 95 percent.
    func candidates(
        among observations: [SkyObservation],
        aimedAt: AircraftAddress? = nil,
        variation: Degrees = 0
    ) -> [SkyObservation] {
        let azimuth = isMagnetic ? azimuth + variation : azimuth
        let candidates = observations.compactMap { observation in
            let isCertain = observation.track.address == aimedAt
            return (isCertain ? -.infinity : improbability(of: observation.position, azimuth))
                .map { (observation: observation, improbability: $0) }
        }
        return candidates.sorted { ($0.improbability, $0.0.track.address) < ($1.improbability, $1.0.track.address) }
            .prefix(Self.maximumCandidateCount).map(\.observation)
    }

    /// The negative logarithm of the likelihood, or `nil` if the aircraft was not in the picture.
    ///
    /// - Parameter azimuth: That of the camera, relative to true north.
    private func improbability(of position: SkyPosition, _ azimuth: Degrees) -> Double? {
        guard position.elevation > 0 else { return nil }
        let forward = SIMD3(azimuth: azimuth, elevation: elevation)
        var minimum: Double?
        // An error of the compass turns everything around the vertical axis.
        for error in stride(from: -3 * Self.compassError, through: 3 * Self.compassError, by: 1) {
            let direction = SIMD3(azimuth: position.azimuth + error, elevation: position.elevation)
            let angle = acos(direction.dot(forward).clamped(to: -1...1)) / radiansPerDegree
            guard angle <= fieldOfView else { continue }
            // People hold the camera so that the aircraft is about in the middle.
            let deviation = pow(error / Self.compassError, 2) + pow(angle / (fieldOfView / 3), 2)
            minimum = min(minimum ?? .infinity, deviation / 2)
        }
        // People take photos of what looks large, and the area of an aircraft shrinks with the square of its distance.
        return minimum.map { $0 + 2 * log(max(0.5, position.slantRange)) }
    }
}
