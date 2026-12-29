import Foundation

/// A source of data, whose providers ask to be credited in the app.
public struct DataSource: Sendable, Identifiable {
    public let name: String
    public let url: URL?
    public let license: String

    public var id: String { name }

    init(_ name: String, _ url: String, license: String) {
        self.name = name
        self.url = URL(string: url)
        self.license = license
    }

    public static let all = [
        DataSource("adsb.lol", "https://adsb.lol", license: "Open Database License 1.0"),
        DataSource("adsb.fi", "https://adsb.fi", license: "Personal, non-commercial use"),
        DataSource(
            "OpenStreetMap contributors",
            "https://www.openstreetmap.org/copyright",
            license: "Open Database License 1.0"
        ),
        DataSource("Aviation Weather Center, NOAA", "https://aviationweather.gov", license: "Public domain"),
        DataSource("CelesTrak", "https://celestrak.org", license: "Free of charge"),
        DataSource("OurAirports", "https://ourairports.com", license: "Public domain"),
        DataSource("Natural Earth", "https://www.naturalearthdata.com", license: "Public domain"),
        DataSource(
            "Virtual Radar Server standing data",
            "https://github.com/vradarserver/standing-data",
            license: "CC0 1.0"
        ),
    ]
}
