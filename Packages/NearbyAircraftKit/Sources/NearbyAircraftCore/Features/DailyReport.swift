import Foundation

/// What was around the user since midnight.
public struct DailyReport: Sendable {
    public let date: Date
    public let log: SpotterLog.Day
    /// The rarest type is first.
    public let types: [AircraftType]
    /// The types that the user has got a card for today.
    public let newTypes: [AircraftType]
}

/// The paths of all aircraft around the user since midnight, as far as the app was open.
///
/// The user shows it to others. The area contains the user, but its center does not tell where they are, and there is nothing
/// outside of it. Where the traffic of the app ends would be a circle around the user.
package struct DailyTraffic: Sendable {
    package let area: CoverageArea
    /// The oldest one is first. Empty if the user does not want the traffic to be recorded.
    package let paths: [RecordedPath]

    package init(_ paths: [RecordedPath], in area: CoverageArea) {
        self.area = area
        self.paths = paths.flatMap { $0.parts(within: area.radius) }
    }

    /// Returns `nil` if the app only receives the traffic close to the user.
    ///
    /// - Parameter radius: How far around the user the app receives everything.
    static func area(around user: Coordinate, radius: NauticalMiles) -> CoverageArea? {
        let area = CoverageArea(
            center: user.rounded(stepsPerDegree: 10),
            // The center is up to 4.3 miles away from the user, and the servers get a place that is up to 0.4 miles away.
            radius: min(radius, AircraftCollection.maximumDistance) - 5
        )
        return area.radius >= 5 ? area : nil
    }

    /// How long at least one aircraft was received.
    package var duration: Seconds {
        var duration = 0.0
        var end = Date.distantPast
        for path in paths {
            duration += max(0, path.end.timeIntervalSince(max(end, path.start)))
            end = max(end, path.end)
        }
        return duration
    }
}

extension AircraftCore {
    package var dailyReport: DailyReport {
        let log = spotterLog.today.value
        let types = log.types.compactMap(Atlas.bundled.aircraftType).sorted { $0.dailyCount < $1.dailyCount }
        let (cards, midnight) = (collection.contents.value?.cards ?? [:], midnight)
        let newTypes = types.filter { (cards[$0.code]?.firstContact.date ?? .distantPast) >= midnight }
        return DailyReport(date: environment.clock.date, log: log, types: types, newTypes: newTypes)
    }

    /// Returns `nil` while it is not known where the user is, and if the app only receives the traffic close to them.
    package func dailyTraffic() async throws -> DailyTraffic? {
        let radius = NauticalMiles(inputs.value.settings.radius)
        guard let area = ownLocation.flatMap({ DailyTraffic.area(around: $0, radius: radius) }) else { return nil }
        let paths = try await recorder.paths(in: midnight...max(midnight, environment.clock.date), around: area)
        return DailyTraffic(paths, in: area)
    }

    /// The beginning of the current day.
    private var midnight: Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = environment.timeZone
        return calendar.startOfDay(for: environment.clock.date)
    }
}
