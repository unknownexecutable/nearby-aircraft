import Foundation
import Testing

@testable import NearbyAircraftCore

@Suite("Ephemeris")
struct EphemerisTests {
    /// Calculated by the library PyEphem, without the refraction of the air.
    private struct Reference: Decodable {
        let body: String
        let date: TimeInterval
        let latitude: Degrees
        let longitude: Degrees
        let azimuth: Degrees
        let elevation: Degrees
    }

    @Test("knows where the sun and the moon are, with an error of less than a tenth of their diameter")
    func findsBodies() throws {
        let references: [Reference] = try TestFiles.reference("celestial-positions")
        #expect(references.count == 120)
        for reference in references {
            let body = reference.body == "sun" ? CelestialBody.sun : .moon
            let location = Coordinate(clampingLatitude: reference.latitude, longitude: reference.longitude)
            let position = body.position(from: location, at: Date(timeIntervalSince1970: reference.date))
            let elevationError = position.elevation - reference.elevation
            // Close to the zenith, the azimuth changes quickly.
            let azimuthError =
                signedDegrees(position.azimuth - reference.azimuth) * cos(reference.elevation * radiansPerDegree)
            #expect(hypot(elevationError, azimuthError) < 0.05, "\(reference)")
        }
    }
}
