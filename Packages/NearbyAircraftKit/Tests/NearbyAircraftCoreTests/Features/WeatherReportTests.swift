import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

@Suite("Weather report")
struct WeatherReportTests {
    private func reports(_ json: String) throws -> [WeatherReport] {
        try JSONDecoder().decode([WeatherReport].self, from: Data(json.utf8))
    }

    private func report(_ fields: String) throws -> WeatherReport {
        try #require(reports(#"[{"icaoId":"KSFO",\#(fields)}]"#).first)
    }

    private struct Reference: Decodable {
        let reports: [WeatherReport]
        /// Whether one of the reports is about clouds.
        let hasReport: Bool
        /// Above sea level.
        let cloudBase: Feet?
    }

    @Test("yields the clouds of the reference data")
    func matchesReference() throws {
        let references: [Reference] = try TestFiles.reference("weather")
        for (index, reference) in references.enumerated() {
            let closest = reference.reports.closest(to: .sanFrancisco)
            #expect((closest != nil) == reference.hasReport, "case \(index)")
            let base = closest.flatMap { report in report.ceiling.map { $0 + report.elevation } }
            #expect((base == nil) == (reference.cloudBase == nil), "case \(index)")
            // The reference data converts the elevation less precisely.
            if let base { #expect(abs(base - (reference.cloudBase ?? .nan)) < 2, "case \(index)") }
        }
    }

    @Test("contains what the station has measured")
    func decodes() throws {
        let report = try report(
            #""temp":14.4,"wdir":"VRB","wspd":4,"visib":2.5,"altim":1016.3,"rawOb":"METAR KSFO","#
                + #""clouds":[{"cover":"FEW","base":300},{"cover":"OVC","base":900}]"#
        )
        #expect(report.temperature == 14.4)
        #expect(report.windDirection == nil)
        #expect(report.windSpeed == 4)
        #expect(report.visibility == 2.5 && !report.isVisibilityMinimum)
        #expect(report.ceiling == 900)
        #expect(report.pressure == 1016.3)
        #expect(report.text == "METAR KSFO")
    }

    @Test(
        "has a flight category that depends on the ceiling and the visibility",
        arguments: [
            (#""visib":"10+","clouds":[]"#, WeatherReport.FlightCategory.visual),
            (#""visib":"6+","clouds":[{"cover":"BKN","base":3000}]"#, .marginalVisual),
            (#""visib":"6+","clouds":[{"cover":"BKN","base":1000}]"#, .marginalVisual),
            (#""visib":2.5,"clouds":[{"cover":"OVC","base":900}]"#, .instrument),
            (#""visib":0.25"#, .lowInstrument), (#""clouds":[{"cover":"VV"}]"#, .lowInstrument),
        ]
    )
    func determinesCategory(fields: String, category: WeatherReport.FlightCategory) throws {
        #expect(try report(fields).flightCategory == category)
    }

    @Test("leaves out what is missing or impossible")
    func handlesMissingValues() throws {
        let report = try report(#""temp":"x","wspd":-5"#)
        #expect(report.temperature == nil)
        #expect(report.windSpeed == nil)
        #expect(report.flightCategory == nil)
        #expect(try self.report(#""wdir":0,"wspd":0"#).windDirection == nil, "Calm wind has no direction.")
    }

    @Test("tells whether one can see further than the station measures", arguments: [("10+", 10), ("6+", 6)])
    func distinguishesVisibility(text: String, miles: Double) throws {
        let report = try report(#""visib":"\#(text)""#)
        #expect(report.visibility == miles && report.isVisibilityMinimum)
    }

    @Test("of the closest airport is used, also where degrees of longitude are short")
    func usesClosestAirport() throws {
        let reports = try reports(
            """
            [{"lat":60.4,"lon":10,"elev":0,"clouds":[{"cover":"OVC","base":1000}]},
             {"lat":60,"lon":10.5,"elev":0,"clouds":[{"cover":"OVC","base":2000}]}]
            """
        )
        let oslo = Coordinate(clampingLatitude: 60, longitude: 10)
        #expect(reports.closest(to: oslo)?.ceiling == 2000)
    }
}
