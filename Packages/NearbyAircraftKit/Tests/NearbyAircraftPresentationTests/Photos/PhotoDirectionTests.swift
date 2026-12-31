import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

@Suite("Aircraft on a photo")
struct PhotoDirectionTests {
    private static func observation(
        _ address: UInt32,
        azimuth: Degrees,
        distance: NauticalMiles,
        altitude: Feet
    ) -> SkyObservation {
        let angle = azimuth * radiansPerDegree
        let point = LocalPoint(x: distance * sin(angle), y: distance * cos(angle))
        let track = Track(.test(AircraftAddress(rawValue: address)))
        return SkyObservation(
            track: track,
            position: SkyPosition(of: point, altitude, observerAltitude: 0),
            contact: AircraftCard.Contact(
                date: Date(timeIntervalSince1970: 0),
                address: track.address,
                name: "",
                registration: .empty,
                distance: distance,
                altitude: .feet(altitude)
            )
        )
    }

    private func candidates(
        azimuth: Degrees,
        elevation: Degrees,
        fieldOfView: Degrees = 33,
        among observations: [SkyObservation]
    ) -> [UInt32] {
        PhotoDirection(DeviceAttitude(azimuth: azimuth, elevation: elevation), fieldOfView: fieldOfView)
            .candidates(among: observations).map(\.track.address.rawValue)
    }

    @Test("is the one in the middle, or a closer one next to it")
    func ranksAircraft() {
        // Both are 18 degrees above the horizon.
        let left = Self.observation(1, azimuth: 80, distance: 5, altitude: 10_000)
        let right = Self.observation(2, azimuth: 100, distance: 5, altitude: 10_000)
        #expect(candidates(azimuth: 82, elevation: 18, among: [right, left]) == [1, 2])
        #expect(candidates(azimuth: 98, elevation: 18, among: [left, right]) == [2, 1])
        let distant = Self.observation(3, azimuth: 82, distance: 20, altitude: 40_000)
        #expect(candidates(azimuth: 82, elevation: 18, among: [distant, left]) == [1, 3])
    }

    @Test("can be somewhere else than the compass says, but not higher or lower")
    func toleratesCompassError() {
        let aircraft = Self.observation(1, azimuth: 90, distance: 5, altitude: 10_000)
        #expect(candidates(azimuth: 115, elevation: 18, fieldOfView: 7, among: [aircraft]) == [1])
        #expect(candidates(azimuth: 130, elevation: 18, fieldOfView: 7, among: [aircraft]).isEmpty)
        #expect(candidates(azimuth: 90, elevation: 28, fieldOfView: 7, among: [aircraft]).isEmpty)
        #expect(candidates(azimuth: 270, elevation: 18, among: [aircraft]).isEmpty)
    }

    @Test("is found with a compass that does not know true north")
    func considersVariation() {
        let aircraft = Self.observation(1, azimuth: 90, distance: 5, altitude: 10_000)
        let other = Self.observation(2, azimuth: 60, distance: 5, altitude: 10_000)
        let direction = PhotoDirection(DeviceAttitude(azimuth: 74, elevation: 18, isMagnetic: true), fieldOfView: 33)
        #expect(direction.candidates(among: [aircraft, other], variation: 13).first?.track.address.rawValue == 1)
        #expect(direction.candidates(among: [aircraft, other], variation: -13).first?.track.address.rawValue == 2)
    }

    @Test("can be anywhere around the user if it is straight above them")
    func supportsZenith() {
        let aircraft = Self.observation(1, azimuth: 200, distance: 0.4, altitude: 30_000)
        #expect(candidates(azimuth: 20, elevation: 85, fieldOfView: 12, among: [aircraft]) == [1])
    }

    @Test("is the one whose name the user has seen in the middle, even if others are closer")
    func trustsUser() {
        let aircraft = (1...9).map { Self.observation($0, azimuth: 90, distance: Double($0) + 3, altitude: 10_000) }
        let direction = PhotoDirection(azimuth: 90, elevation: 12, fieldOfView: 33)
        let candidates = direction.candidates(among: aircraft, aimedAt: AircraftAddress(rawValue: 8))
        #expect(candidates.map(\.track.address.rawValue) == [8, 1, 2, 3, 4])
    }

    @Test("is one of at most five")
    func limitsCount() {
        let aircraft = (1...9).map { Self.observation($0, azimuth: 90, distance: Double($0) + 3, altitude: 10_000) }
        #expect(candidates(azimuth: 90, elevation: 12, among: aircraft) == [1, 2, 3, 4, 5])
    }
}
