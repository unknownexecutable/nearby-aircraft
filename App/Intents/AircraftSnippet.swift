import AppIntents
import NearbyAircraftCore
import NearbyAircraftPresentation
import OSLog
import SwiftUI

/// A small card about an aircraft. It appears with the answer to a question, and stays up to date when the user taps its buttons.
struct AircraftSnippet: SnippetIntent {
    static let title: LocalizedStringResource = "Aircraft"
    static let isDiscoverable = false

    @Parameter(title: "Address") var address: String?
    @Dependency private var model: AppModel

    init() {}

    init(of aircraft: AircraftAddress?) { address = aircraft?.description }

    @MainActor
    func perform() async throws -> some IntentResult & ShowsSnippetView {
        var summary: AircraftSummary?
        if let aircraft = address.flatMap(AircraftAddress.init) { summary = await model.summary(of: aircraft) }
        return .result(view: AircraftSnippetView(summary: summary, units: model.settings.units))
    }
}

struct AircraftSnippetView: View {
    /// `nil` if there is no aircraft.
    let summary: AircraftSummary?
    let units: UnitSystem

    var body: some View {
        VStack(alignment: .leading) {
            if let summary {
                HStack(spacing: 14) {
                    if let type = summary.type { CardView(thumbnailOf: type, isSeen: summary.isSeen).frame(height: 96) }
                    AircraftSummaryText(flight: summary.flight, units: units)
                    Spacer(minLength: 0)
                    let position = summary.flight.skyPosition
                    let dome = SkyDome(
                        with: summary.type,
                        azimuth: position.azimuth,
                        elevation: position.elevation,
                        heading: summary.flight.track.heading,
                        in: .height(summary.flight.altitude)
                    )
                    LineDrawingCanvas(drawing: dome.drawing, size: SkyDome.size)
                        .frame(width: 96)
                        .accessibilityHidden(true)
                }
                HStack { AircraftSummaryButtons(summary: summary) }
            } else {
                Label("No aircraft", systemImage: "airplane")
            }
        }
        .padding()
    }
}

private struct AircraftSummaryText: View {
    let flight: NearbyFlight
    let units: UnitSystem

    var body: some View {
        VStack(alignment: .leading) {
            Text(flight.track.typeName).font(.headline)
            Text("\(flight.track.name), \(units.text(altitude: flight.altitude))")
            Text("\(units.text(distance: flight.distance)) \(flight.skyPosition.azimuth.compassText)")
            Text("\(flight.skyPosition.elevation.angleText) above the horizon")
        }
    }
}

private struct AircraftSummaryButtons: View {
    let summary: AircraftSummary

    var body: some View {
        if let sighting = summary.sighting {
            Label("Seen", systemImage: "checkmark")
            if sighting.points > 0 { Text("+^[\(sighting.points) point](inflect: true)") }
        } else if summary.isInView {
            Button(intent: SightingIntent(of: summary.id)) { Label("I see it", systemImage: "eye") }
        }
        Button(intent: LookUpIntent(for: summary.id)) { Label("Look up", systemImage: "viewfinder") }
        if !summary.isFollowed {
            Button(intent: FollowAircraftIntent(summary.id)) { Label("Follow", systemImage: "bell") }
        }
    }
}

/// Adds an aircraft that the user sees to the collection.
struct SightingIntent: AppIntent {
    static let title: LocalizedStringResource = "I See It"
    static let isDiscoverable = false

    @Parameter(title: "Address") var address: String
    @Dependency private var model: AppModel

    init() {}

    init(of aircraft: AircraftAddress) { address = aircraft.description }

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let aircraft = AircraftAddress(address) else { return .result() }
        do {
            try await model.recordSighting(of: aircraft)
        } catch is AircraftNotInViewError {
            // The button disappears.
        } catch {
            Logger.app.error("The sighting cannot be stored: \(String(describing: error), privacy: .public)")
            throw NotStoredError()
        }
        return .result()
    }

    /// With a text that iOS can show to the user.
    private struct NotStoredError: Error, CustomLocalizedStringResourceConvertible {
        let localizedStringResource = AppModel.Problem.sightingNotStored.text
    }
}

/// Shows the aircraft in the Dynamic Island and on the Lock Screen, without opening the app.
struct FollowAircraftIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Follow an Aircraft"
    static let isDiscoverable = false

    @Parameter(title: "Address") var address: String
    @Dependency private var model: AppModel

    init() {}

    init(_ aircraft: AircraftAddress) { address = aircraft.description }

    @MainActor
    func perform() async throws -> some IntentResult {
        if let aircraft = AircraftAddress(address) { await model.follow(aircraft) }
        return .result()
    }
}

/// Opens the sight, which leads the user to an aircraft.
struct LookUpIntent: AppIntent {
    static let title: LocalizedStringResource = "Look Up"
    static let isDiscoverable = false
    static let supportedModes: IntentModes = .foreground

    @Parameter(title: "Address") var address: String
    @Dependency private var model: AppModel

    init() {}

    init(for aircraft: AircraftAddress) { address = aircraft.description }

    @MainActor
    func perform() async throws -> some IntentResult {
        model.open(.sight(AircraftAddress(address)))
        return .result()
    }
}
