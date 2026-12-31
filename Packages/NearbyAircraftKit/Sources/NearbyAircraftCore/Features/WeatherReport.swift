import Foundation

/// The latest routine report about the weather at an airport (METAR), from the Aviation Weather Center.
public struct WeatherReport: Sendable, Decodable {
    let airport: ShortCode
    let coordinate: Coordinate?
    let elevation: Feet
    /// Whether the report says anything about clouds.
    let describesClouds: Bool

    public let date: Date?
    /// Degrees Celsius, like the dew point.
    public let temperature: Double?
    public let dewPoint: Double?
    /// Where the wind comes from, or `nil` if it is calm or variable.
    public let windDirection: Degrees?
    public let windSpeed: Knots?
    public let gustSpeed: Knots?
    /// In statute miles.
    public let visibility: Double?
    /// Whether one can see at least as far as ``visibility``. Most stations measure only up to 10 miles or 10 kilometers.
    public let isVisibilityMinimum: Bool
    /// The height above the airport of the lowest clouds that cover more than half of the sky, or `nil` if there are none.
    public let ceiling: Feet?
    /// The altitude of the ``ceiling`` above sea level.
    var cloudBase: Feet? { ceiling.map { $0 + elevation } }
    /// In hPa.
    public let pressure: Double?
    /// The report in its original form.
    public let text: String

    private enum CodingKeys: String, CodingKey {
        case airport = "icaoId"
        case latitude = "lat"
        case longitude = "lon"
        case elevation = "elev"
        case date = "obsTime"
        case temperature = "temp"
        case dewPoint = "dewp"
        case windDirection = "wdir"
        case windSpeed = "wspd"
        case gustSpeed = "wgst"
        case visibility = "visib"
        case pressure = "altim"
        case clouds
        case text = "rawOb"
    }

    private struct CloudLayer: Decodable {
        let cover: String?
        /// Missing if the sky cannot be seen from the ground.
        let base: Feet?

        /// Broken, overcast, obscured, or a vertical visibility instead of a cloud base.
        var coversMostOfSky: Bool { ["BKN", "OVC", "OVX", "VV"].contains(cover) }
    }

    /// A value of the wrong type counts as missing. The wind direction can be `VRB` and the visibility `10+`.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        airport = ShortCode(container.text(.airport) ?? "")
        let latitude = container.number(.latitude, in: -90...90)
        let longitude = container.number(.longitude, in: -180...180)
        coordinate = latitude.flatMap { latitude in
            longitude.flatMap { Coordinate(latitude: latitude, longitude: $0) }
        }
        elevation = (container.number(.elevation, in: -500...9000) ?? 0) * feetPerMeter
        date = container.number(.date, in: 1e9...1e11).map { Date(timeIntervalSince1970: $0) }
        temperature = container.number(.temperature, in: -100...70)
        dewPoint = container.number(.dewPoint, in: -100...70)
        windSpeed = container.number(.windSpeed, in: 0...250)
        gustSpeed = container.number(.gustSpeed, in: 0...300)
        // Without any wind, the direction is 0.
        windDirection = windSpeed ?? 0 > 0 ? container.number(.windDirection, in: 0...360) : nil
        visibility =
            container.number(.visibility, in: 0...100)
            ?? container.text(.visibility).flatMap { Double($0.prefix { $0.isNumber || $0 == "." }) }
        isVisibilityMinimum = container.text(.visibility)?.hasSuffix("+") ?? false
        pressure = container.number(.pressure, in: 800...1100)
        text = container.text(.text) ?? ""
        let clouds = try? container.decode([CloudLayer].self, forKey: .clouds)
        describesClouds = clouds != nil
        ceiling = clouds?.filter(\.coversMostOfSky).map { $0.base ?? 0 }.min()
    }

    /// How well pilots can see, as defined by the FAA.
    public enum FlightCategory: String, Sendable {
        case visual = "VFR"
        case marginalVisual = "MVFR"
        case instrument = "IFR"
        case lowInstrument = "LIFR"
    }

    /// `nil` if the report contains neither the visibility nor the ceiling.
    public var flightCategory: FlightCategory? {
        guard visibility != nil || describesClouds else { return nil }
        let ceiling = ceiling ?? .infinity
        let visibility = visibility ?? .infinity
        if ceiling < 500 || visibility < 1 { return .lowInstrument }
        if ceiling < 1000 || visibility < 3 { return .instrument }
        return ceiling <= 3000 || visibility <= 5 ? .marginalVisual : .visual
    }
}

struct WeatherService: Sendable {
    let gateway: RequestGateway

    private static let policy = RequestPolicy(server: "aviationweather.gov", minimumInterval: 5, timeout: 5)
    /// Most airports publish a report per hour.
    static let maximumAge: Seconds = 600

    /// Returns `nil` if the airport has no weather station.
    func report(at airport: ShortCode) async throws -> WeatherReport? {
        // Small airports without a station have a shorter or longer code of their country.
        guard airport.count == 4 else { return nil }
        do {
            return try await reports(URLQueryItem(name: "ids", value: airport.string), priority: .immediate)
                .first { $0.airport == airport }
        } catch FeedError.notFound {
            return nil
        }
    }

    /// Returns the report of the closest station that says something about clouds.
    ///
    /// - Throws: ``FeedError/notFound`` if there is no weather station nearby.
    func report(near location: Coordinate) async throws -> WeatherReport {
        let center = CoarseCoordinate(location).coordinate
        let box = [center.latitude - 0.7, center.longitude - 0.9, center.latitude + 0.7, center.longitude + 0.9]
        let boxText = box.map { String(format: "%.1f", $0) }.joined(separator: ",")
        let reports = try await reports(URLQueryItem(name: "bbox", value: boxText), priority: .routine)
        guard let report = reports.closest(to: location) else { throw FeedError.notFound }
        return report
    }

    private func reports(_ query: URLQueryItem, priority: RequestPriority) async throws -> [WeatherReport] {
        guard
            let url = URL(string: "https://aviationweather.gov/api/data/metar")?
                .appending(queryItems: [URLQueryItem(name: "format", value: "json"), query])
        else { throw FeedError.unsupportedQuery }
        return try await gateway.fetch(
            url,
            from: Self.policy,
            priority: priority,
            maximumAge: Self.maximumAge,
            staleIfError: 10_000
        ) { try JSONDecoder().decode([WeatherReport].self, from: $0) }
    }
}

extension [WeatherReport] {
    /// Returns the report of the closest airport that says something about clouds.
    func closest(to location: Coordinate) -> WeatherReport? {
        let candidates = compactMap { report in
            report.coordinate.map { (report: report, distance: location.distance(to: $0)) }
        }
        return candidates.filter(\.report.describesClouds).min { $0.distance < $1.distance }?.report
    }
}
