@testable import NearbyAircraftCore

/// Two lists of the same area, and the expected tracks.
struct MergedScansReference: Decodable {
    struct Aircraft: Decodable {
        let address: AircraftAddress
        /// The callsign, or the registration if there is none.
        let name: String
        let type: ShortCode
        let category: ShortCode
        let isMilitary: Bool
        let isInDistress: Bool
        /// Relative to the location of the user.
        let position: LocalPoint
        let heading: Degrees?
        let groundSpeed: Knots
        let altitude: ReferenceAltitude
        let verticalRate: FeetPerMinute
        let selectedAltitude: Feet?
        let selectedHeading: Degrees?
        let airframe: Airframe
        /// `nil` in the reports, like the acceleration.
        let turnRate: Double?
        let acceleration: Double?
    }

    let location: Coordinate
    let includesGroundTraffic: Bool
    /// The time of the second list, in seconds since 1970.
    let date: Double
    /// Between the lists.
    let interval: Seconds
    let firstList: ReadsbList<ReadsbAircraft>
    let secondList: ReadsbList<ReadsbAircraft>
    let secondReports: [Aircraft]
    /// The state of each aircraft at the time of the second list.
    let tracks: [Aircraft]

    func reports(in list: ReadsbList<ReadsbAircraft>, at time: Timestamp) -> [PositionReport] {
        list.reports(at: time, around: CoverageArea(center: location, radius: 35)).filter {
            includesGroundTraffic || !$0.altitude.isGround
        }
    }
}
