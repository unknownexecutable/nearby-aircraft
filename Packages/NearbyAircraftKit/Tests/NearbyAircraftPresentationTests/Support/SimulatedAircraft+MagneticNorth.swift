import NearbyAircraftCore
import NearbyAircraftTestKit

extension [SimulatedAircraft] {
    /// Aircraft that fly straight on in the south. Their autopilots tell how far magnetic north lies east of true north.
    static func airliners(
        _ count: UInt32 = 8,
        around center: Coordinate = .sanFrancisco,
        magneticVariation: Degrees
    ) -> [SimulatedAircraft] {
        (0..<count).map { index in
            let position = LocalPoint(x: Double(index) - Double(count) / 2, y: -15)
            var aircraft = SimulatedAircraft(
                address: AircraftAddress(rawValue: UInt32(abs(center.longitude)) << 8 + index),
                callsign: "UAL1",
                start: LocalProjection(center: center).coordinate(of: position),
                heading: 90,
                groundSpeed: 200,
                altitude: 9000
            )
            aircraft.selectedHeading = 90 - magneticVariation
            return aircraft
        }
    }
}
